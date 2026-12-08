import MarrowSim
import SpriteKit
import UIKit

/// Playable M0.5: one composited world using per-pixel lighting and the M0.4 foot-mask contract.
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
    private var controls = SliceTouchControls<ObjectIdentifier>()
    private var aim = 0.0
    private let tilePt: CGFloat
    private let playerNode: SKSpriteNode
    private let relayNode = SKSpriteNode()
    private let relayArrow = SKLabelNode(fontNamed: "Menlo-Bold")
    private let relayMarker = SKLabelNode(fontNamed: "Menlo-Bold")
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
    private var visitorMoving = false
    private var visitorHeading: Facing?
    private let status = SKLabelNode(fontNamed: "Menlo-Bold")
    private let caption = SKLabelNode(fontNamed: "Menlo-Bold")
    private let captionBackdrop = SKShapeNode()
    private var captionQueue = SliceCaptions()
    private let audio = SliceAudio()
    private let repair = SKLabelNode(fontNamed: "Menlo-Bold")
    private let restingWalk = SKShapeNode(circleOfRadius: FloatingStick.radius)
    private let stateOverlay = SKShapeNode()
    private let stateTitle = SKLabelNode(fontNamed: "Menlo-Bold")
    private let stateDetail = SKLabelNode(fontNamed: "Menlo-Bold")
    private let vignette = SKShapeNode()
    // Fixed aim stick in the bottom-right corner; the cone points the way the knob is pushed.
    private let aimBase = SKShapeNode(circleOfRadius: FloatingStick.radius)
    private let aimKnob = SKShapeNode(circleOfRadius: 22)
    private let aimTouchRadius: CGFloat = 90
    private var visionCountdown = 0.0
    private var uploading = false
    private var runGeneration = 0
    private typealias Window = TileRect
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
        material = VisionMaterial(tuning: content.ui.vision, tilePt: content.ui.camera.tilePt, arenaTilesY: sim.grid.height, smoothLighting: true)
        stick = FloatingStick(palette: palette)
        playerNode = SKSpriteNode()
        visitorNode = SKSpriteNode()
        super.init(size: CGSize(width: 844, height: 390))
        scaleMode = .resizeFill
        backgroundColor = palette.color("void")
        let room = content.map.stationRoom.rect
        let station = StationRoomLayer.make(room: content.map.stationRoom, tilePt: tilePt)
        station.position = CGPoint(x: CGFloat(room.x) * tilePt,
                                   y: CGFloat(sim.grid.height - room.y - room.height) * tilePt)
        material.world.addChild(station)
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
        configureActor(relayNode, colour: "marrow", width: 12, height: 20)
        // Keep the rectangular foot mask, but use a solid colour so a dark texture
        // cannot multiply the status tint down to an almost black beacon.
        relayNode.texture = nil
        relayNode.colorBlendFactor = 1
        for label in [relayArrow, relayMarker] {
            label.fontColor = palette.color("raw"); label.zPosition = 210; cameraNode.addChild(label)
        }
        relayArrow.text = "➤"; relayArrow.fontSize = 24
        relayArrow.verticalAlignmentMode = .center
        relayMarker.text = "RELAY"; relayMarker.fontSize = 11
        configureActor(playerNode, colour: "bone", width: 14, height: 24)
        configureActor(visitorNode, colour: "marrow", width: 10, height: 54)
        if let frame = playerAnimator.advance(clip: "idle", facing: .south, dt: 0, fps: 0) { show(frame, on: playerNode) }
        if let frame = visitorAnimator.advance(clip: "idle", facing: .south, dt: 0, fps: 0) {
            show(frame, on: visitorNode)
        }
        for label in [status, caption, repair] {
            label.fontSize = 12; label.fontColor = palette.color("bone")
            label.zPosition = 200; cameraNode.addChild(label)
        }
        status.numberOfLines = 2
        status.verticalAlignmentMode = .top
        status.horizontalAlignmentMode = .left
        repair.text = "HOLD REPAIR"
        caption.fontSize = 13; caption.numberOfLines = 3; caption.verticalAlignmentMode = .bottom
        captionBackdrop.fillColor = palette.color("ink", alpha: 0.85)
        captionBackdrop.strokeColor = .clear; captionBackdrop.zPosition = 199
        cameraNode.addChild(captionBackdrop)
        captionQueue.enqueue("Walk left · aim right · hold REPAIR", seconds: 5)
        captionQueue.enqueue("3 nights to win · 3 Downs to lose", seconds: 5)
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
        playerNode.setScale(CGFloat(SlicePresentation.actorScale))
        visitorNode.setScale(CGFloat(SlicePresentation.actorScale))
        restingWalk.fillColor = palette.color("steel", alpha: 0.08)
        restingWalk.strokeColor = palette.color("steel_hi", alpha: 0.25)
        restingWalk.lineWidth = 2; restingWalk.zPosition = 100
        let restingKnob = SKShapeNode(circleOfRadius: 22)
        restingKnob.fillColor = palette.color("bone", alpha: 0.12)
        restingKnob.strokeColor = .clear
        restingWalk.addChild(restingKnob); cameraNode.addChild(restingWalk)
        stateOverlay.fillColor = palette.color("ink", alpha: 0.88)
        stateOverlay.strokeColor = palette.color("bone", alpha: 0.4)
        stateOverlay.zPosition = 300
        for (label, fontSize, y) in [(stateTitle, CGFloat(32), CGFloat(15)), (stateDetail, CGFloat(14), CGFloat(-25))] {
            label.fontSize = fontSize; label.fontColor = palette.color("bone")
            label.position.y = y; stateOverlay.addChild(label)
        }
        cameraNode.addChild(stateOverlay)
        material.lighting?.setOccluders(sim.field)
        syncActors()
        layoutHUD()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMove(to view: SKView) {
        view.isMultipleTouchEnabled = true
        view.preferredFramesPerSecond = 60
        frameClock.reset(); stepper = FixedStepper()
        audio.start()
        attachedAt = nil; pacingStart = nil; pacingFrames = 0; pacingLogged = false
    }
    override func willMove(from view: SKView) {
        clearControls()
        audio.stop(); captionQueue.reset()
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
        if sim.visitor != nil {
            // Each facing has its own upright PNG. Keep positive scales so sprite alpha and the
            // CPU foot mask agree; visibility samples the simulation foot, not the tall head.
            let watched = sim.visitorWatched
            let clip = watched && !visitorAnimator.clip.isEmpty ? visitorAnimator.clip : (visitorMoving ? "creep" : "idle")
            if let frame = visitorAnimator.advance(clip: clip, facing: visitorHeading,
                                                  dt: dt, fps: watched ? 0 : (visitorMoving ? 6 : 2)) {
                show(frame, on: visitorNode)
            }
        }
    }

    private func syncActors() {
        relayNode.isHidden = sim.relay == nil
        if let relay = sim.relay {
            relayNode.position = point(relay.position)
            relayNode.color = palette.color(relay.broken ? "raw" : "ichor")
            let period = max(1, Int((content.events.darkSlice.relay.blinkSec * Double(Simulation.ticksPerSecond)).rounded()))
            relayNode.alpha = relay.broken && Int(sim.tick) % (period * 2) >= period ? 0.25 : 1
        }
        let playerPose = SlicePresentation.pose(at: sim.player)
        playerNode.position = point(playerPose.position)
        var footTiles = [ObjectIdentifier(playerNode): playerPose.foot]
        if let relay = sim.relay {
            footTiles[ObjectIdentifier(relayNode)] = TilePoint(x: Int(relay.position.x), y: Int(relay.position.y))
        }
        visitorNode.isHidden = sim.visitor == nil
        if let p = sim.visitor {
            let pose = SlicePresentation.pose(at: p, from: previousVisitor, interpolation: stepper.interpolation)
            visitorNode.position = point(pose.position)
            footTiles[ObjectIdentifier(visitorNode)] = pose.foot
        }
        for (i, node) in lampNodes.enumerated() {
            // Fixed-tick pulse: catch-up ticks and replay use the same warning pattern.
            node.alpha = sim.lamps[i].flickering && sim.tick % 4 < 2 ? 0.3 : 1
            let state = sim.lamps[i].severed ? (sim.lamps[i].snuffed ? "snuffed" : "severed") : "lit"
            if lampArt.isEmpty {
                node.color = palette.color(sim.lamps[i].severed ? "ink" : "sodium_core")
                node.colorBlendFactor = sim.lamps[i].severed ? 1 : 0
                continue
            }
            if lampStates[i] != state, let frame = lampArt[state] {
                lampStates[i] = state
                node.colorBlendFactor = 0
                show(frame, on: node)
            }
        }
        // Unique depths keep SpriteKit's order and the CPU mask's order identical even when
        // two feet have exactly the same y (SKView ignores sibling order).
        let ordered = SlicePresentation.depthOrder(sceneYs: feet.map { Double($0.node.position.y) })
        for (rank, index) in ordered.enumerated() { feet[index].node.zPosition = CGFloat(10 + rank) }
        let visibleFeet = feet.filter { !$0.node.isHidden }
        // The image interpolates between ticks, but vision and watching use the current sim foot.
        let key = visibleFeet.map { entry in
            let foot = footTiles[ObjectIdentifier(entry.node)]
            return "\(entry.node.position.x),\(entry.node.position.y),\(entry.node.frame.width),\(entry.node.frame.height),\(foot?.x ?? -1),\(foot?.y ?? -1)"
        }.joined(separator: ";")
        if key != feetKey {
            feetKey = key
            material.setFeet(sprites: visibleFeet, tilePt: tilePt, arenaRows: sim.grid.height, footTiles: footTiles)
        }
        let offset = SlicePresentation.cameraOffset(aim: aim, tilePt: Double(tilePt), width: Double(size.width), height: Double(size.height))
        cameraNode.position = CGPoint(x: playerNode.position.x + CGFloat(offset.x), y: playerNode.position.y + CGFloat(offset.y))
        relayArrow.isHidden = true; relayMarker.isHidden = true
        if let relay = sim.relay, relay.broken, sim.outcome == .playing {
            let p = point(relay.position)
            let dx = p.x - cameraNode.position.x, dy = p.y - cameraNode.position.y
            if abs(dx) > size.width / 2 || abs(dy) > size.height / 2 {
                let scale = min((size.width / 2 - 60) / max(abs(dx), 1),
                                (size.height / 2 - 60) / max(abs(dy), 1))
                relayArrow.position = CGPoint(x: dx * scale, y: dy * scale)
                relayArrow.zRotation = atan2(dy, dx)
                relayMarker.position = CGPoint(x: dx * scale, y: dy * scale - 24)
                relayArrow.isHidden = false; relayMarker.isHidden = false
            }
        }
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
        for _ in 0..<stepper.advance(by: dt) {
            let input = DarkSlice.Input(walkX: Double(stick.vector.dx), walkY: Double(stick.vector.dy), aim: aim, repair: controls.repairing)
            previousVisitor = sim.visitor
            sim.step(input)
            audio.consume(sim.soundEvents)
            captionQueue.consume(sim.soundEvents, messages: sim.captions)
            if let from = previousVisitor, let to = sim.visitor {
                let dx = to.x - from.x, dy = to.y - from.y
                let distance = hypot(dx, dy)
                visitorMoving = distance > 1e-8
                if visitorMoving { visitorHeading = Facing.from(dx: dx / distance, dy: dy / distance) }
            } else { previousVisitor = sim.visitor; visitorMoving = false }
            if controls.setEnabled(sim.health != .down && sim.outcome == .playing) { clearControls() }
        }
        let second = sim.tick / UInt64(Simulation.ticksPerSecond)
        if second >= 5, second <= 15, second != lastLoggedSecond {
            if lastLoggedSecond < 5 { logLine("scene running after five seconds: tick \(sim.tick)") }
            if second > 5 { logLine("scene alive: tick \(sim.tick)") }
            lastLoggedSecond = second
        }
        caption.text = captionQueue.advance(dt)
        caption.isHidden = caption.text?.isEmpty ?? true
        captionBackdrop.isHidden = caption.isHidden
        animateActors(dt: dt, walk: sim.health == .down ? .zero : stick.vector)
        syncActors()
        layoutHUD()
        let pos = sim.cyclePosition
        status.text = "\(pos.phase.rawValue.uppercased()) · NIGHT \(pos.cycle) · \(sim.health.rawValue.uppercased()) · \(sim.playerLight.rawValue)"
        status.text! += "\nRELAY: " + (sim.relay.map { $0.broken ? "BROKEN · FIX BEFORE DAWN" : "FIXED" } ?? "STANDBY") + " · \(sim.downs)/\(DarkSlice.downsToLose) Downs"
        vignette.alpha = sim.outcome != .playing ? 0 : sim.health == .down ? 0.95 : sim.health == .bleeding ? 0.75 : sim.health == .hurt ? 0.5 : sim.holdTelegraph ? 0.3 : 0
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
        material.lighting?.update(field: sim.field, sources: sim.lightSources,
                                  player: SIMD2(Double(playerNode.position.x / tilePt), Double(playerNode.position.y / tilePt)),
                                  aim: aim, ambient: sim.ambient, time: currentTime, dt: dt)
        material.setFrame(sceneOrigin: transform.origin, scenePerPixel: transform.perPixel,
                          player: SIMD2(Float(playerNode.position.x), Float(playerNode.position.y)), aim: Float(aim),
                          originMap: SIMD2(Float(activeWindow.x), Float(activeWindow.y)),
                          texSize: SIMD2(Float(activeWindow.width), Float(activeWindow.height)))
    }
    private func layoutHUD() {
        status.position = CGPoint(x: -size.width / 2 + 60, y: size.height / 2 - 30)
        restingWalk.position = CGPoint(x: -size.width / 2 + 96, y: -size.height / 2 + 96)
        restingWalk.isHidden = stick.isActive || sim.health == .down || sim.outcome != .playing
        aimBase.isHidden = sim.health == .down || sim.outcome != .playing
        repair.isHidden = aimBase.isHidden
        stateOverlay.path = CGPath(roundedRect: CGRect(x: -min(260, size.width / 2 - 30), y: -65,
                                                       width: min(520, size.width - 60), height: 140),
                                   cornerWidth: 8, cornerHeight: 8, transform: nil)
        stateOverlay.isHidden = sim.health != .down && sim.outcome == .playing
        switch sim.outcome {
        case .survived:
            stateTitle.text = "SURVIVED"
            stateDetail.text = "Three nights survived · tap to restart"
        case .lost:
            stateTitle.text = "RUN ENDED"
            stateDetail.text = "Three Downs · tap to restart"
        case .playing:
            stateTitle.text = sim.downCause == .taken ? "TAKEN" : "DOWN"
            stateDetail.text = "Wake in \(Int(ceil(sim.downRemainingSec)))s · \(sim.downs)/3 Downs"
        }
        caption.position = CGPoint(x: 0, y: -size.height / 2 + 28)
        caption.preferredMaxLayoutWidth = max(100, size.width - 2 * (96 + FloatingStick.radius + 12))
        captionBackdrop.path = CGPath(roundedRect: caption.frame.insetBy(dx: -8, dy: -4), cornerWidth: 4, cornerHeight: 4, transform: nil)
        aimBase.position = CGPoint(x: size.width / 2 - 96, y: -size.height / 2 + 96)
        repair.position = CGPoint(x: size.width / 2 - 96, y: -size.height / 2 + 196)
        vignette.path = CGPath(rect: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height), transform: nil)
    }
    private func uploadVision() {
        let w = SlicePresentation.visionWindow(cameraX: Double(cameraNode.position.x), cameraY: Double(cameraNode.position.y),
                                               width: Double(size.width), height: Double(size.height),
                                               tilePt: Double(tilePt), arenaRows: sim.grid.height,
                                               spriteOverhang: feet.map { Double($0.node.frame.height) }.max() ?? 0)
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
        let generation = runGeneration
        VisionTextureUpload.fill(texture, bytes: bytes) { [weak self] copied in
            guard let self, self.runGeneration == generation else { return }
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
        if sim.outcome != .playing { restart(); return }
        guard sim.health != .down else { return }
        for touch in touches {
            let local = touch.location(in: cameraNode)
            let region: SliceTouchControls<ObjectIdentifier>.Region
            if near(repair, local) { region = .repair }
            else if hypot(local.x - aimBase.position.x, local.y - aimBase.position.y) <= aimTouchRadius { region = .aim }
            else if touch.location(in: view).x < view.bounds.width * 0.45 { region = .walk }
            else { region = .none }
            guard controls.begin(ObjectIdentifier(touch), in: region) else { continue }
            switch region {
            case .walk: stick.begin(touch, in: view)
            case .aim: updateAim(touch)
            case .repair, .none: break
            }
        }
    }
    private func clearControls() {
        stick.end(); controls.reset(); aimKnob.position = .zero
    }
    private func restart() {
        clearControls()
        sim = DarkSlice(content: content)
        material.lighting?.setOccluders(sim.field)
        controls.setEnabled(true)
        runGeneration += 1; uploading = false
        material.attach(texture: SKTexture(data: Data([0, 0, 0, 255]), size: CGSize(width: 1, height: 1)))
        activeWindow = Window(x: 0, y: 0, width: 1, height: 1)
        stepper = FixedStepper(); frameClock.reset()
        aim = 0; previousVisitor = nil; visitorMoving = false; visitorHeading = nil
        playerAnimator = ClipAnimator(clips: ["walk": PlaceholderArt.clip("player", "walk"), "idle": PlaceholderArt.clip("player", "idle")])
        visitorAnimator = ClipAnimator(clips: ["creep": PlaceholderArt.clip("visitor", "creep"), "idle": PlaceholderArt.clip("visitor", "idle")])
        audio.stop(); audio.start(); captionQueue.reset()
        captionQueue.enqueue("3 nights to win · 3 Downs to lose", seconds: 3)
        visionCountdown = 0; ready = nil; feetKey = ""
        syncActors(); layoutHUD()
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
        for touch in touches {
            let id = ObjectIdentifier(touch)
            if controls.aim == id { updateAim(touch) }
            if controls.repair == id { controls.move(id, insideRepair: near(repair, touch.location(in: cameraNode))) }
        }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { release(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { release(touches) }
    private func release(_ touches: Set<UITouch>) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            if controls.walk == id { stick.end() }
            if controls.aim == id { aimKnob.position = .zero }
            controls.end(id)
        }
    }
}
