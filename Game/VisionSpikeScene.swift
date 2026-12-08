import MarrowSim
import QuartzCore
import SpriteKit

/// M0.4 vision-shader spike. A fixed arena, not the campaign map: four placeholder tile layers, 1,000
/// y-sorted sprites (tall ones overhang upward), a night cone, two lamps and a rock wall.
///
/// Presented by `VisionSpikeHost` through `SKRenderer`, so the perf overlay can time the command buffer.
/// `SKRenderer` does not call `didMove(to:)`. Setup is in `init`; the frame loop is `update`.
final class VisionSpikeScene: SKScene {
    static let spriteBudget = 1000
    static let layerCount = 4
    static let paletteNames = [
        "void", "flesh", "bruise", "marrow", "cartilage", "ink", "rock", "rock_hi",
        "teletype", "rust", "steel", "bone", "raw", "sodium", "sodium_core", "iron", "steel_hi",
    ]
    /// `buildings.json` lamp. The spike does not run the power sim; these match the data.
    static let lampRadius = 4.0
    static let lampEdge = 0.4
    /// Radians per second while auto-rotate is on. A full turn is about six seconds.
    static let rotateSpeed = 1.1

    private(set) var spriteCount = 0
    private(set) var tallCount = 0
    private(set) var mode: VisionSpikeMode = .shader
    private(set) var autoRotate = true
    private(set) var losMilliseconds = 0.0
    private(set) var uploadMilliseconds = 0.0
    private(set) var intersectingCount = 0
    private var benchmarkSprites: [(node: SKSpriteNode, foot: CGPoint, image: VisionFootMask.Image)] = []
    var onControlChanged: (() -> Void)?

    private let tuning: UIFile.Vision
    private let tilePt: CGFloat
    private let columns: Int
    private let rows: Int
    private let playerTile: (x: Int, y: Int)
    private let wallX: Int
    private let material: VisionMaterial
    private var field: VisionField
    private let lamps: [VisionField.Lamp]
    private let cameraNode = SKCameraNode()
    private var visionTexture: SKMutableTexture?
    private var window = Window(originX: 0, originY: 0, width: 1, height: 1)
    private var drawableSize = CGSize(width: 2532, height: 1170)
    private var desiredWindow = Window(originX: 0, originY: 0, width: 1, height: 1)
    private var uploadInFlight = false
    private var readyUpload: (texture: SKMutableTexture, window: Window)?
    private var aim = 0.0
    /// Hold the cone pointing east for the first moments so a launch screenshot still shows it on the wall.
    private var elapsed = 0.0
    private var lastTime: TimeInterval?
    private var losAccum = 0.0
    private var didUpload = false
    private var frames = 0

    init(content: Content, palette: Palette) {
        tuning = content.ui.vision
        tilePt = CGFloat(content.ui.camera.tilePt)
        columns = 32
        rows = 16
        playerTile = (12, 8)
        wallX = 15
        material = VisionMaterial(tuning: content.ui.vision, tilePt: content.ui.camera.tilePt, arenaTilesY: rows, smoothLighting: true)
        field = VisionField(width: columns, height: rows)
        lamps = [
            VisionField.Lamp(x: 9, y: 8, radius: Self.lampRadius, edgeLight: Self.lampEdge),
            VisionField.Lamp(x: 18, y: 8, radius: Self.lampRadius, edgeLight: Self.lampEdge),
        ]
        super.init(size: CGSize(width: 844, height: 390))
        scaleMode = .resizeFill
        backgroundColor = palette.color("void")
        anchorPoint = .zero

        for y in 2...13 { field.setBlocked(true, x: wallX, y: y) }
        material.lighting?.setOccluders(field)
        addChild(material.world)
        addLayers(palette)
        addSprites(palette)
        addChild(cameraNode)
        camera = cameraNode
        cameraNode.position = tileCenter(playerTile.x, playerTile.y)
        layoutBenchmarkSprites()
        logLine("vision spike ready: layers \(Self.layerCount) sprites \(spriteCount) tall \(tallCount)")
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func toggleMode() {
        mode = mode.next
        material.setEnabled(mode != .off)
        material.setFallback(mode == .fallback)
        onControlChanged?()
    }

    func benchmarkMode(_ value: VisionSpikeMode) {
        while mode != value { toggleMode() }
        resetBenchmarkMotion()
    }

    func resetBenchmarkMotion() {
        autoRotate = true
        aim = 0
        elapsed = 2.5
        lastTime = nil
    }

    func toggleAutoRotate() {
        autoRotate.toggle()
        onControlChanged?()
    }

    /// View point, origin top-left. The player sits at the camera centre, so the view centre is the cone origin.
    func aim(at viewPoint: CGPoint, viewSize: CGSize) {
        let dx = viewPoint.x - viewSize.width / 2
        let dy = viewSize.height / 2 - viewPoint.y
        guard dx * dx + dy * dy > 64 else { return }
        aim = atan2(Double(dy), Double(dx))
        autoRotate = false
        onControlChanged?()
    }

    func adopt(viewSize: CGSize, drawableSize pixels: CGSize) {
        if pixels.width > 0 && pixels.height > 0 { drawableSize = pixels }
        guard viewSize.width > 1, viewSize.height > 1 else { return }
        if abs(viewSize.width - size.width) > 0.5 || abs(viewSize.height - size.height) > 0.5 {
            size = viewSize
            layoutBenchmarkSprites()
        }
    }

    override func update(_ currentTime: TimeInterval) {
        if size.width < 64 || size.height < 64 {
            size = CGSize(width: 844, height: 390)
        }
        let frameTime = lastTime.map { currentTime - $0 } ?? 0
        lastTime = currentTime
        elapsed += max(frameTime, 0)
        // Cap a hitch so one slow frame cannot whip the cone around. Still advances at 1 fps.
        if autoRotate, elapsed > 2.5, frameTime > 0 {
            aim += min(frameTime, 0.1) * Self.rotateSpeed
            if aim > .pi { aim -= 2 * .pi }
            if aim < -.pi { aim += 2 * .pi }
        }
        // Publish completed pixels and their matching transform together at a frame boundary.
        if let ready = readyUpload {
            visionTexture = ready.texture
            window = ready.window
            material.attach(texture: ready.texture)
            readyUpload = nil
        }
        rebuildWindowIfNeeded()
        losAccum += frameTime
        let period = 1 / tuning.losHz
        if !uploadInFlight && (!didUpload || losAccum >= period) {
            losAccum = 0
            didUpload = true
            uploadVision()
        }
        let lightPlayer = tileCenter(playerTile.x, playerTile.y)
        material.lighting?.update(field: field, sources: lamps,
                                  player: SIMD2(Double(lightPlayer.x / tilePt), Double(lightPlayer.y / tilePt)),
                                  aim: aim, ambient: 0, time: currentTime, dt: max(0, frameTime))
        pushUniforms()
        frames += 1
        if frames <= 5 || frames % 30 == 0 {
            logLine("vision spike frame \(frames) sprites \(spriteCount) mode \(mode.rawValue.lowercased()) size \(Int(size.width))x\(Int(size.height))")
        }
    }

    // MARK: Arena

    private struct Window {
        var originX: Int
        var originY: Int
        var width: Int
        var height: Int
    }

    private func tileCenter(_ x: Int, _ y: Int) -> CGPoint {
        CGPoint(x: (CGFloat(x) + 0.5) * tilePt, y: (CGFloat(rows - y) - 0.5) * tilePt)
    }

    private func southFoot(_ x: Int, _ y: Int) -> CGPoint {
        CGPoint(x: (CGFloat(x) + 0.5) * tilePt, y: CGFloat(rows - y - 1) * tilePt)
    }

    private func addLayers(_ palette: Palette) {
        var ground = PixelBuffer(width: columns * 32, height: rows * 32)
        var decal = PixelBuffer(width: columns * 32, height: rows * 32)
        var rock = PixelBuffer(width: columns * 32, height: rows * 32)
        var marks = PixelBuffer(width: columns * 32, height: rows * 32)
        let flesh = palette.rgb("flesh")
        let bruise = palette.rgb("bruise")
        let marrow = palette.rgb("marrow")
        let cartilage = palette.rgb("cartilage")
        let ink = palette.rgb("ink")
        let rockBody = palette.rgb("rock")
        let rockHi = palette.rgb("rock_hi")
        let teletype = palette.rgb("teletype")
        let rust = palette.rgb("rust")

        for y in 0..<rows {
            for x in 0..<columns {
                let fill: Palette.RGB
                if x == wallX && y >= 2 && y <= 13 {
                    fill = marrow
                } else if x > wallX {
                    fill = bruise
                } else {
                    fill = flesh
                }
                ground.fillTile(x: x, y: y, color: fill)
                for py in 0..<32 { ground.set(px: x * 32, py: y * 32 + py, ink) }
                for px in 0..<32 { ground.set(px: x * 32 + px, py: y * 32, ink) }
                if x < wallX, (x + y) % 5 == 0 {
                    decal.set(px: x * 32 + 14, py: y * 32 + 18, cartilage)
                    decal.set(px: x * 32 + 15, py: y * 32 + 18, cartilage)
                    decal.set(px: x * 32 + 20, py: y * 32 + 10, ink)
                }
                if x == wallX && y >= 2 && y <= 13 {
                    rock.fillTile(x: x, y: y, color: rockBody)
                    for py in 0..<32 {
                        rock.set(px: x * 32, py: y * 32 + py, rockHi)
                        rock.set(px: x * 32 + 31, py: y * 32 + py, ink)
                    }
                }
            }
        }
        // Amber sits north of rust, in the west lamp pool, clear of the overlay corners.
        marks.fillRect(px: 6 * 32 + 8, py: 4 * 32 + 8, w: 10, h: 10, color: teletype)
        marks.fillRect(px: 6 * 32 + 8, py: 11 * 32 + 8, w: 10, h: 10, color: rust)

        placeLayer(ground.texture(), z: 0)
        placeLayer(decal.texture(), z: 1)
        placeLayer(rock.texture(), z: 2)
        placeLayer(marks.texture(), z: 3)
    }

    private func placeLayer(_ texture: SKTexture, z: CGFloat) {
        let node = SKSpriteNode(texture: texture, size: CGSize(width: CGFloat(columns) * tilePt, height: CGFloat(rows) * tilePt))
        node.anchorPoint = .zero
        node.position = .zero
        node.zPosition = z
        material.world.addChild(node)
    }

    private func addSprites(_ palette: Palette) {
        let prop = PixelArt.prop(palette)
        let tallTex = PixelArt.tall(palette, body: "steel", head: "bone")
        let lampTex = PixelArt.lamp(palette)
        let markerTex = PixelArt.tall(palette, body: "raw", head: "raw")
        let playerTex = PixelArt.tall(palette, body: "bone", head: "steel_hi")
        var tall = 0
        var placed = 0

        func spawn(texture: VisionFootMask.Image, x: Int, y: Int, tallSprite: Bool, slot: Int) {
            let node = SKSpriteNode(texture: texture.texture, size: texture.texture.size())
            node.anchorPoint = CGPoint(x: 0.5, y: 0)
            var foot = southFoot(x, y)
            foot.x += CGFloat(slot - 1) * 7
            foot.y += CGFloat(slot) * 2
            node.position = foot
            node.zPosition = 10
            material.world.addChild(node)
            benchmarkSprites.append((node, foot, texture))
            if tallSprite { tall += 1 }
            placed += 1
        }

        spawn(texture: playerTex, x: playerTile.x, y: playerTile.y, tallSprite: true, slot: 1)
        spawn(texture: lampTex, x: 9, y: 8, tallSprite: true, slot: 1)
        spawn(texture: lampTex, x: 18, y: 8, tallSprite: true, slot: 1)
        spawn(texture: markerTex, x: 17, y: 8, tallSprite: true, slot: 1)

        var spots: [(Int, Int)] = []
        for y in 0..<rows {
            for x in 0..<columns where !reserved(x, y) {
                spots.append((x, y))
            }
        }
        var rng = SimRNG(seed: 0x4D30_3454)
        for i in stride(from: spots.count - 1, through: 1, by: -1) {
            spots.swapAt(i, rng.nextIndex(below: i + 1))
        }
        var slot = 0
        while placed < Self.spriteBudget && slot < 8 {
            for spot in spots where placed < Self.spriteBudget {
                let tallSprite = placed % 7 == 0
                spawn(texture: tallSprite ? tallTex : prop, x: spot.0, y: spot.1, tallSprite: tallSprite, slot: slot)
            }
            slot += 1
        }
        spriteCount = placed
        tallCount = tall
    }

    private func reserved(_ x: Int, _ y: Int) -> Bool {
        if x == wallX && y >= 2 && y <= 13 { return true }
        if (7...9).contains(y) && x <= wallX { return true }
        if abs(x - 9) <= 1 && abs(y - 8) <= 1 { return true }
        if abs(x - 18) <= 1 && abs(y - 8) <= 1 { return true }
        if x == 17 && y == 8 { return true }
        if x == playerTile.x && y == playerTile.y { return true }
        if x == 6 && (y == 4 || y == 11) { return true }
        return false
    }

    // MARK: Vision texture

    private func rebuildWindowIfNeeded() {
        let margin = 3
        let halfW = Int((size.width / tilePt / 2).rounded(.up)) + margin
        let halfH = Int((size.height / tilePt / 2).rounded(.up)) + margin
        let next = Window(originX: playerTile.x - halfW, originY: playerTile.y - halfH,
                          width: max(halfW * 2 + 1, 1), height: max(halfH * 2 + 1, 1))
        guard next.width != window.width || next.height != window.height
                || next.originX != window.originX || next.originY != window.originY
                || visionTexture == nil else { return }
        desiredWindow = next
        didUpload = false
    }

    private func uploadVision() {
        let started = CACurrentMediaTime()
        let window = desiredWindow
        let texture = SKMutableTexture(size: CGSize(width: CGFloat(window.width), height: CGFloat(window.height)))
        texture.filteringMode = .nearest
        uploadInFlight = true
        let night = tuning.cone.night
        let soft = tuning.coneSoftEdgeTiles
        let player = tileCenter(playerTile.x, playerTile.y)
        var bytes = [UInt8](repeating: 0, count: window.width * window.height * 4)
        let southY = window.originY + window.height - 1
        for ty in 0..<window.height {
            let mapY = southY - ty
            for tx in 0..<window.width {
                let mapX = window.originX + tx
                let i = (ty * window.width + tx) * 4
                bytes[i + 3] = 255
                guard field.contains(mapX, mapY) else { continue }
                let propagated = field.light(x: mapX, y: mapY, lamps: lamps, ambient: 0)
                let los = field.hasLineOfSight(fromX: playerTile.x, fromY: playerTile.y, toX: mapX, toY: mapY)
                if los {
                    let centre = tileCenter(mapX, mapY)
                    let dx = Double((centre.x - player.x) / tilePt)
                    let dy = Double((centre.y - player.y) / tilePt)
                    let dist = (dx * dx + dy * dy).squareRoot()
                    let cone = VisionCone.amount(dx: dx, dy: dy, aim: aim, halfAngle: night.halfAngle,
                                                 radius: night.radius, softTiles: soft)
                    if cone > 0.02 || VisionRules.perceived(light: propagated, distance: dist, los: los, tuning: tuning) {
                        field.remember(x: mapX, y: mapY)
                    }
                }
                bytes[i] = byte(propagated)
                bytes[i + 1] = field.isRemembered(x: mapX, y: mapY) ? 255 : 0
                bytes[i + 2] = los ? 255 : 0
            }
        }
        losMilliseconds = (CACurrentMediaTime() - started) * 1000
        // modifyPixelData's length is the total tightly packed allocation. Never infer a row stride.
        VisionTextureUpload.fill(texture, bytes: bytes) { [weak self] copied in
            guard let self else { return }
            self.uploadInFlight = false
            self.uploadMilliseconds = (CACurrentMediaTime() - started) * 1000
            if copied {
                self.readyUpload = (texture, window)
            } else {
                self.didUpload = false
                logLine("vision texture copy rejected, need \(bytes.count)")
            }
        }
    }

    /// Clamp actual sprite bounds into the camera workload, including after a viewport resize.
    private func layoutBenchmarkSprites() {
        let viewport = CGRect(x: cameraNode.position.x - size.width / 2,
                              y: cameraNode.position.y - size.height / 2,
                              width: size.width, height: size.height)
        for (node, nominal, _) in benchmarkSprites {
            let half = node.size.width / 2
            node.position = CGPoint(x: min(max(nominal.x, viewport.minX + half), viewport.maxX - half),
                                    y: min(max(nominal.y, viewport.minY), viewport.maxY - node.size.height))
        }
        // Rank the final feet, using insertion index only when their Ys coincide. Unique Z works
        // with ignoresSiblingOrder and cannot let a slot farther north cover a nearer foot.
        let sorted = benchmarkSprites.enumerated().sorted {
            $0.element.node.position.y == $1.element.node.position.y ? $0.offset < $1.offset
                : $0.element.node.position.y > $1.element.node.position.y
        }
        for (rank, entry) in sorted.enumerated() { entry.element.node.zPosition = CGFloat(10 + rank) }
        // Point-aligned nearest pixel art keeps cached coverage and the world raster identical.
        for entry in benchmarkSprites {
            entry.node.position.x = entry.node.position.x.rounded()
            entry.node.position.y = entry.node.position.y.rounded()
        }
        material.setFeet(sprites: benchmarkSprites.map { (node: $0.node, image: $0.image) }, tilePt: tilePt, arenaRows: rows)
        intersectingCount = benchmarkSprites.filter { $0.node.frame.intersects(viewport) }.count
        precondition(intersectingCount == Self.spriteBudget, "benchmark must draw all 1,000 sprite bounds")
        logLine("vision workload intersecting \(intersectingCount) of \(spriteCount)")
    }

    private func byte(_ unit: Double) -> UInt8 {
        UInt8((min(max(unit, 0), 1) * 255).rounded())
    }

    private func pushUniforms() {
        let originX = cameraNode.position.x - size.width / 2
        let originY = cameraNode.position.y - size.height / 2
        let player = tileCenter(playerTile.x, playerTile.y)
        let transform = VisionViewportTransform(sceneMin: SIMD2(Float(originX), Float(originY)),
                                                sceneSize: SIMD2(Float(size.width), Float(size.height)),
                                                viewportSize: SIMD2(Float(drawableSize.width), Float(drawableSize.height)))
        material.setFrame(
            sceneOrigin: transform.origin,
            scenePerPixel: transform.perPixel,
            player: SIMD2(Float(player.x), Float(player.y)),
            aim: Float(aim),
            originMap: SIMD2(Float(window.originX), Float(window.originY)),
            texSize: SIMD2(Float(window.width), Float(window.height)))
        material.setFallback(mode == .fallback)
    }
}

// MARK: - Placeholder pixels

/// RGBA, row 0 at the top of the sprite. Matches `TileLayer`'s buffer order: the first stored row is the
/// first row of the image. If a device shows the arena upside down, swap the row when writing.
private struct PixelBuffer {
    let width: Int
    let height: Int
    private(set) var bytes: [UInt8]

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        bytes = [UInt8](repeating: 0, count: width * height * 4)
    }

    mutating func set(px: Int, py: Int, _ color: Palette.RGB, alpha: UInt8 = 255) {
        guard px >= 0, py >= 0, px < width, py < height else { return }
        let i = (py * width + px) * 4
        bytes[i] = color.r
        bytes[i + 1] = color.g
        bytes[i + 2] = color.b
        bytes[i + 3] = alpha
    }

    mutating func fillTile(x: Int, y: Int, color: Palette.RGB) {
        fillRect(px: x * 32, py: y * 32, w: 32, h: 32, color: color)
    }

    mutating func fillRect(px: Int, py: Int, w: Int, h: Int, color: Palette.RGB) {
        for y in py..<(py + h) {
            for x in px..<(px + w) {
                set(px: x, py: y, color)
            }
        }
    }

    func texture() -> SKTexture {
        let texture = SKTexture(data: Data(bytes), size: CGSize(width: CGFloat(width), height: CGFloat(height)))
        texture.filteringMode = .nearest
        return texture
    }
}

private enum PixelArt {
    static func prop(_ palette: Palette) -> VisionFootMask.Image {
        var image = PixelBuffer(width: 32, height: 32)
        let body = palette.rgb("steel")
        let ink = palette.rgb("ink")
        image.fillRect(px: 6, py: 8, w: 20, h: 18, color: body)
        outline(of: &image, ink: ink)
        return VisionFootMask.Image(texture: image.texture(), width: image.width, height: image.height, rgba: image.bytes)
    }

    static func tall(_ palette: Palette, body: String, head: String) -> VisionFootMask.Image {
        var image = PixelBuffer(width: 32, height: 64)
        let ink = palette.rgb("ink")
        image.fillRect(px: 8, py: 6, w: 16, h: 18, color: palette.rgb(head))
        image.fillRect(px: 10, py: 24, w: 12, h: 28, color: palette.rgb(body))
        image.fillRect(px: 6, py: 50, w: 20, h: 12, color: palette.rgb(body))
        outline(of: &image, ink: ink)
        return VisionFootMask.Image(texture: image.texture(), width: image.width, height: image.height, rgba: image.bytes)
    }

    static func lamp(_ palette: Palette) -> VisionFootMask.Image {
        var image = PixelBuffer(width: 32, height: 64)
        let ink = palette.rgb("ink")
        image.fillRect(px: 14, py: 16, w: 4, h: 40, color: palette.rgb("iron"))
        image.fillRect(px: 8, py: 4, w: 16, h: 14, color: palette.rgb("sodium"))
        image.fillRect(px: 12, py: 8, w: 8, h: 6, color: palette.rgb("sodium_core"))
        image.fillRect(px: 10, py: 54, w: 12, h: 8, color: palette.rgb("iron"))
        outline(of: &image, ink: ink)
        return VisionFootMask.Image(texture: image.texture(), width: image.width, height: image.height, rgba: image.bytes)
    }

    /// 1 px ink around opaque pixels, staying inside the buffer. Alpha stays 0 or 255.
    static func outline(of image: inout PixelBuffer, ink: Palette.RGB) {
        let w = image.width
        let h = image.height
        var edge: [(Int, Int)] = []
        for y in 0..<h {
            for x in 0..<w {
                let here = image.bytes[(y * w + x) * 4 + 3] == 0
                if !here { continue }
                let neighbours = [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                if neighbours.contains(where: { nx, ny in
                    nx >= 0 && ny >= 0 && nx < w && ny < h && image.bytes[(ny * w + nx) * 4 + 3] > 0
                }) {
                    edge.append((x, y))
                }
            }
        }
        for (x, y) in edge { image.set(px: x, py: y, ink) }
    }
}
