import MarrowSim
import SpriteKit
import UIKit

/// Playable M0.5: one composited world using the unchanged M0.4 shader and foot mask.
final class DarkSliceScene: SKScene {
    var onSpikeRequested: (() -> Void)?
    var onWalkRequested: (() -> Void)?
    private let content: Content
    private let palette: Palette
    private var sim: DarkSlice
    private var stepper = FixedStepper()
    private var frameClock = FrameClock()
    private let material: VisionMaterial
    private let cameraNode = SKCameraNode()
    private let stick: FloatingStick
    private var aimTouch: UITouch?
    private var repairTouch: UITouch?
    private var aim = 0.0
    private let tilePt: CGFloat
    private let playerNode: SKSpriteNode
    private let visitorNode: SKSpriteNode
    private var lampNodes: [SKSpriteNode] = []
    private var feet: [(node: SKSpriteNode, image: VisionFootMask.Image)] = []
    // Placeholder pixel art (Art/placeholder). Empty when the PNGs are missing; rectangles then remain.
    private var playerAnimator = ClipAnimator(clips: ["walk": PlaceholderArt.clip("player", "walk"),
                                                      "idle": PlaceholderArt.clip("player", "idle")])
    private var visitorAnimator = ClipAnimator(clips: ["creep": PlaceholderArt.clip("visitor", "creep"),
                                                       "idle": PlaceholderArt.clip("visitor", "idle")])
    private let lampArt: [String: SpriteFrame] = {
        var art: [String: SpriteFrame] = [:]
        for state in ["lit", "snuffed", "severed"] {
            if let frame = PlaceholderArt.frame("lamp_\(state)") { art[state] = frame }
        }
        return art
    }()
    private var lampStates: [String] = []
    private var previousVisitor: TilePosition?
    /// The Visitor steps in discrete jumps; keep the creep clip running briefly after each step.
    private var visitorCreepHold = 0.0
    private var terrain: SKTileMapNode?
    private var terrainWindow: Window?
    private let status = SKLabelNode(fontNamed: "Menlo-Bold")
    private let caption = SKLabelNode(fontNamed: "Menlo-Bold")
    private let repair = SKLabelNode(fontNamed: "Menlo-Bold")
    private let spike = SKLabelNode(fontNamed: "Menlo-Bold")
    private let walk = SKLabelNode(fontNamed: "Menlo-Bold")
    private let vignette = SKShapeNode()
    // Fixed aim stick in the bottom-right corner; the cone points the way the knob is pushed.
    private let aimBase = SKShapeNode(circleOfRadius: FloatingStick.radius)
    private let aimKnob = SKShapeNode(circleOfRadius: 22)
    private let aimTouchRadius: CGFloat = 90
    private var visionCountdown = 0.0
    private var captionSeconds = 0.0
    private var uploading = false
    private struct Window: Equatable { let x, y, width, height: Int }
    private var activeWindow = Window(x: 0, y: 0, width: 1, height: 1)
    private var ready: (SKTexture, Window)?
    private var feetKey = ""
    private var attachedAt: Double?
    private var pacingStart: Double?
    private var pacingFrames = 0
    private var pacingLogged = false
    private var lastLoggedSecond: UInt64 = 0

    init(content: Content, palette: Palette) {
        self.content = content; self.palette = palette
        sim = DarkSlice(content: content)
        tilePt = CGFloat(content.ui.camera.tilePt)
        material = VisionMaterial(tuning: content.ui.vision, tilePt: content.ui.camera.tilePt, arenaTilesY: sim.grid.height)
        stick = FloatingStick(palette: palette)
        playerNode = SKSpriteNode()
        visitorNode = SKSpriteNode()
        super.init(size: CGSize(width: 844, height: 390))
        scaleMode = .resizeFill
        backgroundColor = palette.color("void")
        addChild(material.world)
        addChild(cameraNode); camera = cameraNode
        stick.attach(to: cameraNode)
        for lamp in sim.lamps {
            let node = makeActor(colour: "sodium_core", width: 8, height: 40)
            if let lit = lampArt["lit"] { show(lit, on: node) }
            node.position = point(TilePosition(x: Double(lamp.x) + 0.5, y: Double(lamp.y) + 0.5))
            lampNodes.append(node)
        }
        lampStates = Array(repeating: "", count: lampNodes.count)
        configureActor(playerNode, colour: "bone", width: 14, height: 24)
        configureActor(visitorNode, colour: "marrow", width: 10, height: 54)
        if let frame = playerAnimator.advance(clip: "idle", facing: .south, dt: 0, fps: 0) { show(frame, on: playerNode) }
        if let frame = visitorAnimator.advance(clip: "idle", facing: .south, dt: 0, fps: 0) {
            show(frame, on: visitorNode)
        }
        for label in [status, caption, repair, spike, walk] {
            label.fontSize = 12; label.fontColor = palette.color("bone")
            label.zPosition = 200; cameraNode.addChild(label)
        }
        status.horizontalAlignmentMode = .left
        repair.text = "HOLD REPAIR"; spike.text = "VISION SPIKE"; walk.text = "M0.4 WALK"
        caption.text = "Left stick walks · right stick aims · repair beside a broken lamp · survive 3 nights"
        caption.fontSize = 11
        captionSeconds = 10
        vignette.strokeColor = palette.color("marrow")
        vignette.lineWidth = 32; vignette.fillColor = .clear; vignette.zPosition = 150
        cameraNode.addChild(vignette)
        aimBase.fillColor = palette.color("steel", alpha: 0.25)
        aimBase.strokeColor = palette.color("steel_hi", alpha: 0.6)
        aimBase.lineWidth = 2; aimBase.zPosition = 100
        aimKnob.fillColor = palette.color("bone", alpha: 0.7)
        aimKnob.strokeColor = .clear
        aimBase.addChild(aimKnob)
        cameraNode.addChild(aimBase)
        syncActors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMove(to view: SKView) {
        view.isMultipleTouchEnabled = true
        view.preferredFramesPerSecond = 60
        frameClock.reset(); stepper = FixedStepper()
        attachedAt = nil; pacingStart = nil; pacingFrames = 0; pacingLogged = false
    }
    override func willMove(from view: SKView) {
        stick.end(); aimTouch = nil; repairTouch = nil
        frameClock.reset()
    }
    private func point(_ p: TilePosition) -> CGPoint {
        CGPoint(x: p.x * Double(tilePt), y: (Double(sim.grid.height) - p.y) * Double(tilePt))
    }
    private func makeActor(colour: String, width: Int, height: Int) -> SKSpriteNode {
        let node = SKSpriteNode()
        configureActor(node, colour: colour, width: width, height: height)
        return node
    }
    private func configureActor(_ node: SKSpriteNode, colour: String, width: Int, height: Int) {
        let rgb = palette.rgb(colour)
        var bytes = [UInt8]()
        for _ in 0..<(width * height) { bytes += [rgb.r, rgb.g, rgb.b, 255] }
        let texture = SKTexture(data: Data(bytes), size: CGSize(width: width, height: height))
        texture.filteringMode = .nearest
        let image = VisionFootMask.Image(texture: texture, width: width, height: height, rgba: bytes)
        node.texture = texture; node.size = CGSize(width: width, height: height)
        node.anchorPoint = CGPoint(x: 0.5, y: 0)
        material.world.addChild(node)
        feet.append((node, image))
    }
    /// Swaps in an art frame, keeping the bottom-centre anchor, and refreshes the foot-mask source alpha.
    private func show(_ frame: SpriteFrame, on node: SKSpriteNode) {
        guard node.texture !== frame.texture else { return }
        node.texture = frame.texture
        node.size = CGSize(width: CGFloat(frame.foot.width), height: CGFloat(frame.foot.height))
        node.anchorPoint = CGPoint(x: 0.5, y: 0)
        if let i = feet.firstIndex(where: { $0.node === node }) { feet[i].image = frame.foot }
        feetKey = ""
    }

    private func animateActors(dt: Double, walk: CGVector) {
        let walking = Facing.from(dx: Double(walk.dx), dy: Double(walk.dy))
        // Style bible §8: player walk 10 fps, idle 2 fps breathe.
        if let frame = playerAnimator.advance(clip: walking == nil ? "idle" : "walk", facing: walking,
                                              dt: dt, fps: walking == nil ? 2 : 10) {
            show(frame, on: playerNode)
        }
        if let visitor = sim.visitor {
            var heading: Facing?
            visitorCreepHold = max(0, visitorCreepHold - dt)
            if let previous = previousVisitor {
                heading = Facing.from(dx: visitor.x - previous.x, dy: visitor.y - previous.y)
                if heading != nil { visitorCreepHold = 1.0 }
            }
            previousVisitor = visitor
            let moving = visitorCreepHold > 0
            // Watched: frozen mid-stride. Unwatched and stepping: slow 6 fps creep. Otherwise idle.
            let watched = sim.visitorWatched
            // While watched keep the current clip so the frozen pose does not jump to idle.
            let clip = watched && !visitorAnimator.clip.isEmpty ? visitorAnimator.clip : (moving ? "creep" : "idle")
            if let frame = visitorAnimator.advance(clip: clip, facing: heading,
                                                  dt: dt, fps: watched ? 0 : (moving ? 6 : 2)) {
                show(frame, on: visitorNode)
            }
        } else {
            previousVisitor = nil
        }
    }

    private func syncActors() {
        playerNode.position = point(sim.player)
        visitorNode.isHidden = sim.visitor == nil
        if let p = sim.visitor { visitorNode.position = point(p) }
        for (i, node) in lampNodes.enumerated() {
            if lampArt.isEmpty {
                node.color = palette.color(sim.lamps[i].severed ? "ink" : "sodium_core")
                node.colorBlendFactor = sim.lamps[i].severed ? 1 : 0
                continue
            }
            // The slice only knows severed or not; "snuffed" art is bundled for a later Off state.
            let state = sim.lamps[i].severed ? "severed" : "lit"
            if lampStates[i] != state, let frame = lampArt[state] {
                lampStates[i] = state
                node.colorBlendFactor = 0
                show(frame, on: node)
            }
        }
        for entry in feet { entry.node.zPosition = 10000 - entry.node.position.y }
        let visibleFeet = feet.filter { !$0.node.isHidden }
        let key = visibleFeet.map { "\($0.node.position.x),\($0.node.position.y)" }.joined(separator: ";")
        if key != feetKey {
            feetKey = key
            material.setFeet(sprites: visibleFeet, tilePt: tilePt, arenaRows: sim.grid.height)
        }
        cameraNode.position = playerNode.position
    }
    override func update(_ currentTime: TimeInterval) {
        guard let view else { return }
        let dt = frameClock.advance(to: currentTime)
        if attachedAt == nil { attachedAt = currentTime }
        if currentTime - (attachedAt ?? currentTime) >= 2 {
            if pacingStart == nil { pacingStart = currentTime }
            pacingFrames += 1
        }
        if !pacingLogged, let start = pacingStart, currentTime - start >= 5 {
            pacingLogged = true
            let elapsed = currentTime - start
            logLine(String(format: "frame pacing post-warmup: %.1f fps (%d updates in %.1fs); SKView.preferredFramesPerSecond 60", Double(pacingFrames) / elapsed, pacingFrames, elapsed))
        }
        stick.move(in: view)
        let input = DarkSlice.Input(walkX: Double(stick.vector.dx), walkY: Double(stick.vector.dy), aim: aim, repair: repairTouch != nil)
        for _ in 0..<stepper.advance(by: dt) {
            sim.step(input)
            if !sim.captions.isEmpty {
                caption.text = sim.captions.map { event in
                    let arrow = abs(event.dx) > abs(event.dy) ? (event.dx < 0 ? "←" : "→") : (event.dy < 0 ? "↑" : "↓")
                    return "\(arrow) \(event.text)"
                }.joined(separator: " · ")
                captionSeconds = 4
            }
        }
        let second = sim.tick / UInt64(Simulation.ticksPerSecond)
        if second >= 5, second <= 15, second != lastLoggedSecond {
            if lastLoggedSecond < 5 { logLine("scene running after five seconds: tick \(sim.tick)") }
            if second > 5 { logLine("scene alive: tick \(sim.tick)") }
            lastLoggedSecond = second
        }
        captionSeconds -= dt
        caption.alpha = captionSeconds > 0 ? 1 : 0
        animateActors(dt: dt, walk: stick.vector)
        syncActors()
        layoutHUD()
        let pos = sim.cyclePosition
        status.text = "\(pos.phase.rawValue.uppercased()) · NIGHT \(pos.cycle) · \(sim.health.rawValue.uppercased()) · \(sim.playerLight.rawValue)"
        vignette.alpha = sim.health == .down ? 0.95 : sim.health == .bleeding ? 0.75 : sim.health == .hurt ? 0.5 : sim.holdTelegraph ? 0.3 : 0
        if let (texture, window) = ready {
            material.attach(texture: texture); activeWindow = window; ready = nil
        }
        visionCountdown -= dt
        if visionCountdown <= 0 && !uploading {
            visionCountdown = 1 / content.ui.vision.losHz
            uploadVision()
        }
        let screenScale = view.contentScaleFactor
        let transform = VisionViewportTransform(
            sceneMin: SIMD2(Float(cameraNode.position.x - size.width / 2), Float(cameraNode.position.y - size.height / 2)),
            sceneSize: SIMD2(Float(size.width), Float(size.height)),
            viewportSize: SIMD2(Float(view.bounds.width * screenScale), Float(view.bounds.height * screenScale)))
        material.setFrame(sceneOrigin: transform.origin, scenePerPixel: transform.perPixel,
                          player: SIMD2(Float(playerNode.position.x), Float(playerNode.position.y)), aim: Float(aim),
                          originMap: SIMD2(Float(activeWindow.x), Float(activeWindow.y)),
                          texSize: SIMD2(Float(activeWindow.width), Float(activeWindow.height)))
    }
    private func layoutHUD() {
        status.position = CGPoint(x: -size.width / 2 + 60, y: size.height / 2 - 30)
        spike.position = CGPoint(x: size.width / 2 - 120, y: size.height / 2 - 30)
        walk.position = CGPoint(x: size.width / 2 - 120, y: size.height / 2 - 66)
        caption.position = CGPoint(x: 0, y: -size.height / 2 + 28)
        aimBase.position = CGPoint(x: size.width / 2 - 96, y: -size.height / 2 + 96)
        repair.position = CGPoint(x: size.width / 2 - 96, y: -size.height / 2 + 196)
        vignette.path = CGPath(rect: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height), transform: nil)
    }
    private func uploadVision() {
        let halfW = Int(ceil(size.width / tilePt / 2)) + 2
        let halfH = Int(ceil(size.height / tilePt / 2)) + 2
        let w = Window(x: Int(sim.player.x) - halfW, y: Int(sim.player.y) - halfH, width: halfW * 2 + 1, height: halfH * 2 + 1)
        if terrainWindow != w {
            terrain?.removeFromParent()
            let node = TileLayer.make(grid: sim.grid, palette: palette, tilePt: tilePt, window: (w.x, w.y, w.width, w.height),
                                      placeholderArt: true)
            terrainWindow = w
            material.world.addChild(node); terrain = node
        }
        var bytes = sim.field.windowBytes(originX: w.x, originY: w.y, tilesWide: w.width, tilesHigh: w.height,
                                         viewerX: Int(sim.player.x), viewerY: Int(sim.player.y), lamps: sim.lightSources, ambient: sim.ambient)
        for ty in 0..<w.height {
            for tx in 0..<w.width {
                let x = w.x + tx, y = w.y + w.height - 1 - ty
                let p = TilePosition(x: Double(x) + 0.5, y: Double(y) + 0.5)
                let i = (ty * w.width + tx) * 4
                if bytes[i + 2] > 0 && (sim.coneAmount(at: p) > 0.02 || VisionRules.perceived(light: Double(bytes[i]) / 255, distance: hypot(p.x - sim.player.x, p.y - sim.player.y), los: true, tuning: content.ui.vision)) {
                    sim.remember(x: x, y: y); bytes[i + 1] = 255
                }
            }
        }
        let texture = SKMutableTexture(size: CGSize(width: w.width, height: w.height))
        uploading = true
        VisionTextureUpload.fill(texture, bytes: bytes) { [weak self] copied in
            guard let self else { return }
            self.uploading = false
            if copied { self.ready = (texture, w) }
            else { logLine("dark slice WARNING: vision upload rejected") }
        }
    }
    private func near(_ label: SKLabelNode, _ p: CGPoint) -> Bool {
        abs(p.x - label.position.x) <= 70 && abs(p.y - label.position.y) <= 28
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let view else { return }
        for touch in touches {
            let local = touch.location(in: cameraNode)
            if near(spike, local) { onSpikeRequested?() }
            else if near(walk, local) { onWalkRequested?() }
            else if near(repair, local) && repairTouch == nil { repairTouch = touch }
            else if aimTouch == nil && hypot(local.x - aimBase.position.x, local.y - aimBase.position.y) <= aimTouchRadius {
                aimTouch = touch; updateAim(touch)
            }
            else if touch.location(in: view).x < view.bounds.width * 0.45 && !stick.isActive { stick.begin(touch, in: view) }
        }
    }
    private func updateAim(_ touch: UITouch) {
        let p = touch.location(in: cameraNode)
        let dx = p.x - aimBase.position.x, dy = p.y - aimBase.position.y
        let length = hypot(dx, dy)
        if length > 8 { aim = atan2(Double(dy), Double(dx)) }
        let clamp = min(1, FloatingStick.radius / max(length, 1))
        aimKnob.position = CGPoint(x: dx * clamp, y: dy * clamp)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = aimTouch, touches.contains(touch) { updateAim(touch) }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { release(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { release(touches) }
    private func release(_ touches: Set<UITouch>) {
        if let touch = stick.touch, touches.contains(touch) { stick.end() }
        if let touch = aimTouch, touches.contains(touch) { aimTouch = nil; aimKnob.position = .zero }
        if let touch = repairTouch, touches.contains(touch) { repairTouch = nil }
    }
}
