import MarrowSim
import SpriteKit

/// Presentation state only. Static lamp rows are cached; moving the player rebuilds one 4 KB row.
/// No fragment ray march: six lamps, at most six depth comparisons per light, one composite pass.
final class VisionLighting {
    private let tuning: UIFile.Vision
    private let tilePt: Double
    private let rows: Int
    private var map: VisionShadowMap?
    private var sprites: [SKSpriteNode] = []
    private var footTiles: [ObjectIdentifier: TilePoint] = [:]
    private var fades: [ObjectIdentifier: Double] = [:]
    private var targets: [ObjectIdentifier: Double] = [:]
    private var targetAge = 1.0
    private var rowCache: [Int: (SIMD2<Double>, [UInt8])] = [:]
    private let shadows = SKUniform(name: "u_shadows", texture: SKTexture(data: Data([0, 0, 0, 255]), size: CGSize(width: 1, height: 1)))
    private let footData = SKUniform(name: "u_footData", texture: SKTexture(data: Data([0, 0, 0, 255]), size: CGSize(width: 1, height: 1)))
    // x = foot count, y = torch intensity, z = ambient, w reserved.
    private let parameters = SKUniform(name: "u_lighting", vectorFloat4: SIMD4(1, 1, 0, 0))
    private let grainPhase = SKUniform(name: "u_grainPhase", vectorFloat2: .zero)
    private let lamps = (0..<VisionShadowMap.lampLimit).map {
        SKUniform(name: "u_lamp\($0)", vectorFloat4: .zero)
    }
    var uniforms: [SKUniform] { [shadows, footData, parameters, grainPhase] + lamps }

    init(tuning: UIFile.Vision, tilePt: Double, rows: Int) {
        self.tuning = tuning; self.tilePt = tilePt; self.rows = rows
    }

    /// Call at world creation/reset and whenever solid geometry changes. Does not alter VisionField.
    func setOccluders(_ field: VisionField) {
        var blocked = [Bool]()
        blocked.reserveCapacity(field.width * field.height)
        for y in 0..<field.height {
            for x in 0..<field.width { blocked.append(field.isBlocked(x: x, y: field.height - 1 - y)) }
        }
        map = VisionShadowMap(width: field.width, height: field.height, blocked: blocked)
        rowCache.removeAll(); fades.removeAll(); targets.removeAll(); targetAge = 1
    }

    func setSprites(_ nodes: [SKSpriteNode], footTiles: [ObjectIdentifier: TilePoint] = [:]) {
        sprites = nodes
        self.footTiles = footTiles
        let ids = Set(nodes.map { ObjectIdentifier($0) })
        fades = fades.filter { ids.contains($0.key) }
        targets = targets.filter { ids.contains($0.key) }
        targetAge = 1
    }

    func update(field: VisionField, sources: [VisionField.Lamp], player: SIMD2<Double>, aim: Double,
                ambient: Double, time: Double, dt: Double) {
        guard let map else { return }
        // Light selection affects presentation only. Closest pools win if a future scene exceeds six.
        let selected = sources.sorted {
            hypot(Double($0.x) + 0.5 - player.x, Double(rows) - Double($0.y) - 0.5 - player.y)
            < hypot(Double($1.x) + 0.5 - player.x, Double(rows) - Double($1.y) - 0.5 - player.y)
        }.prefix(VisionShadowMap.lampLimit)
        var origins = [player]
        for (i, lamp) in selected.enumerated() {
            let origin = SIMD2(Double(lamp.x) + 0.5, Double(rows) - Double(lamp.y) - 0.5)
            origins.append(origin)
            let phase = Double(lamp.x * 13 + lamp.y * 7)
            let flicker = 0.96 + 0.025 * sin(time * 7.1 + phase) + 0.015 * sin(time * 13.7 + phase)
            lamps[i].vectorFloat4Value = SIMD4(Float(origin.x), Float(origin.y), Float(min(lamp.radius, VisionShadowMap.reach)), Float(flicker))
        }
        for i in selected.count..<VisionShadowMap.lampLimit { lamps[i].vectorFloat4Value = .zero }
        var changed = false
        for (i, origin) in origins.enumerated() where rowCache[i]?.0 != origin {
            rowCache[i] = (origin, map.row(from: origin)); changed = true
        }
        if changed {
            var bytes = [UInt8]()
            for i in 0...VisionShadowMap.lampLimit {
                bytes += rowCache[i]?.1 ?? [UInt8](repeating: 0, count: VisionShadowMap.rowWidth * 4)
            }
            shadows.textureValue = texture(bytes, width: VisionShadowMap.rowWidth, height: VisionShadowMap.lampLimit + 1)
        }
        parameters.vectorFloat4Value = SIMD4(Float(max(1, sprites.count)),
                                           Float(0.97 + 0.02 * sin(time * 8.3) + 0.01 * sin(time * 17.1)),
                                           Float(ambient), 0)
        grainPhase.vectorFloat2Value = SIMD2(Float(Int(time * 24) % 1024), Float(Int(time * 17) % 1024))
        updateFeet(field: field, sources: sources, player: player, aim: aim, ambient: ambient, dt: dt)
    }

    private func updateFeet(field: VisionField, sources: [VisionField.Lamp], player: SIMD2<Double>,
                            aim: Double, ambient: Double, dt: Double) {
        targetAge += dt
        let refresh = targetAge >= 1 / tuning.losHz
        if refresh { targetAge = 0 }
        let count = max(1, sprites.count)
        var bytes = [UInt8](repeating: 0, count: count * 4)
        for (i, node) in sprites.enumerated() {
            let id = ObjectIdentifier(node)
            // Explicit simulation feet keep interpolated actors in the same tile as gameplay.
            // Without an override, retain the spike's original south-edge anchor convention.
            let foot = footTiles[id] ?? TilePoint(
                x: Int(floor(Double(node.position.x) / tilePt)),
                y: rows - 1 - Int(floor(Double(node.position.y) / tilePt)))
            let x = foot.x, y = foot.y
            if refresh || targets[id] == nil {
                let dx = Double(x) + 0.5 - player.x, dy = Double(rows - y) - 0.5 - player.y
                let los = field.hasLineOfSight(fromX: Int(floor(player.x)), fromY: Int(floor(Double(rows) - player.y)), toX: x, toY: y)
                let cone = tuning.cone.night
                let amount = VisionCone.amount(dx: dx, dy: dy, aim: aim, halfAngle: cone.halfAngle,
                                               radius: cone.radius, softTiles: tuning.coneSoftEdgeTiles)
                let light = field.light(x: x, y: y, lamps: sources, ambient: ambient)
                targets[id] = los && (amount > 0.02 || VisionRules.perceived(light: light, distance: hypot(dx, dy), los: los, tuning: tuning)) ? 1 : 0
            }
            let fade = VisionFade.advance(fades[id] ?? 0, toward: targets[id] ?? 0, dt: dt)
            fades[id] = fade
            bytes[i * 4] = UInt8(clamping: x + 128)
            bytes[i * 4 + 1] = UInt8(clamping: y + 128)
            bytes[i * 4 + 2] = UInt8((fade * 255).rounded())
            bytes[i * 4 + 3] = 255
        }
        footData.textureValue = texture(bytes, width: count, height: 1)
    }

    private func texture(_ bytes: [UInt8], width: Int, height: Int) -> SKTexture {
        let result = SKTexture(data: Data(bytes), size: CGSize(width: width, height: height))
        result.filteringMode = .nearest
        return result
    }
}
