import MarrowSim
import SpriteKit
import UIKit

/// The walk-mode scene: placeholder tile map, a placeholder player driven through MarrowSim commands,
/// a following camera and the floating stick. Rendering only; all state changes go through `Simulation`.
final class GameScene: SKScene {
    let readout = DebugReadout()

    let content: Content
    private var sim: Simulation
    private var stepper = FixedStepper()
    private let tilePt: CGFloat
    private let buildNumber: String

    private let cameraNode = SKCameraNode()
    private let playerNode: SKSpriteNode
    private let facingNode: SKSpriteNode
    private let stick: FloatingStick

    #if DEBUG
    private var attachments = 0
    private var reattachedTick: UInt64?
    #endif
    private var frameClock = FrameClock()
    private var attachedAt: TimeInterval?
    /// Last sim second written to the smoke-test log. Stays 0 until the scene has run five seconds.
    private var lastLoggedSecond: UInt64 = 0
    private var pacingStart: TimeInterval?
    private var pacingFrames = 0
    private var fpsWindowStart: TimeInterval?
    private var fpsWindowFrames = 0
    private var measuredFPS = 0.0
    private var didLogPacing = false
    private var didLogFramePin = false
    private var pendingCommands: [Command] = []
    private var sentWalk = CGVector.zero
    private var readoutCountdown: TimeInterval = 0

    init(content: Content, palette: Palette, seed: UInt64, buildNumber: String) {
        self.content = content
        self.buildNumber = buildNumber
        sim = Simulation(content: content, seed: seed)
        tilePt = CGFloat(content.ui.camera.tilePt)

        playerNode = SKSpriteNode(color: palette.color("bone"), size: CGSize(width: 16, height: 24))
        playerNode.anchorPoint = CGPoint(x: 0.5, y: 0.25)
        playerNode.zPosition = 10
        facingNode = SKSpriteNode(color: palette.color("sodium_core"), size: CGSize(width: 6, height: 6))
        facingNode.position = CGPoint(x: 0, y: -6)
        facingNode.zPosition = 1
        playerNode.addChild(facingNode)
        stick = FloatingStick(palette: palette)

        super.init(size: CGSize(width: content.ui.frameWidth, height: content.ui.frameHeight))
        scaleMode = .resizeFill
        backgroundColor = palette.color("void")

        let tiles = TileLayer.make(grid: sim.grid, palette: palette, tilePt: tilePt)
        tiles.zPosition = 0
        addChild(tiles)
        addChild(playerNode)
        addChild(cameraNode)
        camera = cameraNode
        stick.attach(to: cameraNode)
        playerNode.position = scenePoint(sim.player)
        cameraNode.position = playerNode.position
        let grid = content.ui.input.buttonGrid
        logLine("walk HUD: \(grid.layout), \(grid.buttons.joined(separator: " ")) \(Int(grid.buttonPt))pt on \(Int(grid.pitchPt))pt pitch")
    }

    var ui: UIFile { content.ui }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func willMove(from view: SKView) {
        stick.end()
        // Stop a walk command even if the detached stick never receives touchesEnded.
        pendingCommands.removeAll()
        pendingCommands.append(.walk(dx: 0, dy: 0))
        sentWalk = .zero
    }

    override func didMove(to view: SKView) {
        #if DEBUG
        attachments += 1
        if attachments > 1, ProcessInfo.processInfo.arguments.contains("walkRoundTrip") {
            reattachedTick = sim.tick
        }
        #endif
        frameClock.reset()
        stepper = FixedStepper()
        attachedAt = nil
        pacingStart = nil
        pacingFrames = 0
        didLogPacing = false
        fpsWindowStart = nil
        fpsWindowFrames = 0
        measuredFPS = 0
        readoutCountdown = 0
        view.isMultipleTouchEnabled = true
        view.ignoresSiblingOrder = true
        pinFrameRate(view)
    }

    /// `showsFPS` is not used. Under SpriteView it drew "1.0 fps" and is not the frame clock.
    /// The ticker prints the rate of `update`, and this pins the view if something else lowered it.
    private func pinFrameRate(_ view: SKView) {
        guard view.preferredFramesPerSecond != 60 else { return }
        if !didLogFramePin {
            didLogFramePin = true
            logLine("SKView.preferredFramesPerSecond was \(view.preferredFramesPerSecond); pinned to 60")
        }
        view.preferredFramesPerSecond = 60
    }

    /// Tile units (map axes, y down) to scene points (y up).
    private func scenePoint(_ p: TilePosition) -> CGPoint {
        CGPoint(x: p.x * tilePt, y: (Double(sim.grid.height) - p.y) * tilePt)
    }

    // MARK: Frame loop

    override func update(_ currentTime: TimeInterval) {
        let frameTime = frameClock.advance(to: currentTime)
        if let view { pinFrameRate(view) }
        noteFrame(at: currentTime)

        queueWalkIfChanged()
        let scale = readout.timeScale
        stepper.maxTicksPerFrame = Simulation.maxCatchUpTicks * scale
        let ticks = stepper.advance(by: frameTime * Double(scale))
        for _ in 0..<ticks {
            sim.step(pendingCommands)
            pendingCommands.removeAll()
        }

        #if DEBUG
        if let before = reattachedTick {
            precondition(readout.timeScale == 60 && frameTime == 0 && sim.tick == before,
                         "returning to WALK advanced detached time")
            precondition(stick.vector == .zero && sentWalk == .zero, "returning to WALK retained input")
            reattachedTick = nil
            logLine("walk round trip PASS: 60x, zero detached ticks, released input")
        }
        #endif
        let t = stepper.interpolation
        let from = sim.previousPlayer, to = sim.player
        playerNode.position = scenePoint(TilePosition(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
        if stick.vector != .zero {
            facingNode.position = CGPoint(x: stick.vector.dx * 12, y: 6 - stick.vector.dy * 12)
        }
        followPlayer(frameTime: frameTime)

        readoutCountdown -= frameTime
        if readoutCountdown <= 0 {
            readoutCountdown = 0.2
            updateReadout()
        }
        // Log once a sim second from five seconds through fifteen. CI waits for the
        // five-second line, then requires a later line so a crash during that wait fails.
        let second = sim.tick / UInt64(Simulation.ticksPerSecond)
        if second >= 5, second <= 15, second != lastLoggedSecond {
            let crossedFive = lastLoggedSecond < 5
            lastLoggedSecond = second
            if crossedFive {
                logLine("scene running after five seconds: tick \(sim.tick)")
            }
            if second > 5 {
                logLine("scene alive: tick \(sim.tick)")
            }
        }
    }

    private func noteFrame(at currentTime: TimeInterval) {
        if attachedAt == nil { attachedAt = currentTime }
        // Exclude launch/reattachment warmup from the CI pacing sample.
        if currentTime - (attachedAt ?? currentTime) >= 2, pacingStart == nil { pacingStart = currentTime }
        if fpsWindowStart == nil { fpsWindowStart = currentTime }
        if let pacingStart, currentTime > pacingStart { pacingFrames += 1 }
        fpsWindowFrames += 1
        if let start = fpsWindowStart, currentTime - start >= 0.5 {
            measuredFPS = Double(fpsWindowFrames) / (currentTime - start)
            fpsWindowFrames = 0
            fpsWindowStart = currentTime
        }
        if !didLogPacing, let pacingStart, currentTime - pacingStart >= 5 {
            didLogPacing = true
            let elapsed = currentTime - pacingStart
            let fps = elapsed > 0 ? Double(pacingFrames) / elapsed : 0
            let preferred = view?.preferredFramesPerSecond ?? -1
            let fpsText = String(format: "%.1f", fps)
            let elapsedText = String(format: "%.1f", elapsed)
            logLine("frame pacing post-warmup: \(fpsText) fps (\(pacingFrames) updates in \(elapsedText)s); SKView.preferredFramesPerSecond \(preferred)")
        }
    }

    private func queueWalkIfChanged() {
        let v = stick.vector
        guard v != sentWalk else { return }
        sentWalk = v
        pendingCommands.append(.walk(dx: Double(v.dx), dy: Double(v.dy)))
    }

    private func followPlayer(frameTime: TimeInterval) {
        let smoothing = content.ui.camera.smoothingSec
        let k = smoothing > 0 ? 1 - exp(-frameTime / smoothing) : 1
        let target = playerNode.position
        cameraNode.position = CGPoint(x: cameraNode.position.x + (target.x - cameraNode.position.x) * k,
                                      y: cameraNode.position.y + (target.y - cameraNode.position.y) * k)
    }

    private func updateReadout() {
        let p = sim.cyclePosition
        let phase = "CYCLE \(p.cycle) · \(p.phase.rawValue.uppercased()) · \(Int(p.secondsIntoPhase)) / \(Int(p.phaseLength)) s"
        let fps = measuredFPS > 0 ? String(format: "%.0f fps", measuredFPS) : "— fps"
        let detail = "\(fps) · tick \(sim.tick) · seed \(sim.seed) · tile \(Int(sim.player.x)),\(Int(sim.player.y)) · build \(buildNumber)"
        readout.set(phase: phase, detail: detail)
    }

    // MARK: Touches

    /// A `ui.json` rect in the safe-area frame, scaled onto this device.
    private func viewRect(_ rect: PointRect, in view: SKView) -> CGRect {
        let safe = view.bounds.inset(by: view.safeAreaInsets)
        let sx = safe.width / CGFloat(ui.frameWidth), sy = safe.height / CGFloat(ui.frameHeight)
        return CGRect(x: safe.minX + CGFloat(rect.x) * sx, y: safe.minY + CGFloat(rect.y) * sy,
                      width: CGFloat(rect.width) * sx, height: CGFloat(rect.height) * sy)
    }

    /// `ui.json` `walkModeHud.stickZone`. It reaches the screen edge when it touches the frame edge,
    /// so a thumb in the inset still counts.
    private func stickZone(in view: SKView) -> CGRect {
        let zone = ui.walkModeHud.stickZone
        var rect = viewRect(zone, in: view)
        if zone.x <= 0 {
            rect = CGRect(x: view.bounds.minX, y: rect.minY, width: rect.maxX - view.bounds.minX, height: rect.height)
        }
        if zone.y + zone.height >= ui.frameHeight {
            rect.size.height = view.bounds.maxY - rect.minY
        }
        return rect
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let view else { return }
        let scale = viewRect(WalkHUD.timeScaleButton(in: ui), in: view)
        if touches.contains(where: { scale.contains($0.location(in: view)) }) {
            readout.cycleTimeScale()
            return
        }
        let spike = viewRect(WalkHUD.spikeButton, in: view)
        if touches.contains(where: { spike.contains($0.location(in: view)) }) {
            logLine("vision spike opened from the walk HUD")
            readout.requestSpike()
            return
        }
        guard !stick.isActive else { return }
        let zone = stickZone(in: view)
        if let touch = touches.first(where: { zone.contains($0.location(in: view)) }) {
            stick.begin(touch, in: view)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let view, let touch = stick.touch, touches.contains(touch) else { return }
        stick.move(in: view)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = stick.touch, touches.contains(touch) {
            stick.end()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchesEnded(touches, with: event)
    }
}
