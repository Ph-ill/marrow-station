import Foundation

/// Per-tile line of sight and lamp light for the vision shader (§8.3, §12.4).
///
/// Rock blocks. The destination tile is visible even when it is itself rock, so a wall face can be seen
/// and lit; every other rock tile the segment touches blocks. A diagonal seam (two rocks touching only
/// at a corner) blocks too, which is what keeps light from leaking through a crack. The cone is not
/// baked in here: `VisionCone` is sampled per fragment so the edge stays smooth while the texture
/// updates at `ui.vision.losHz`.
public struct VisionField: Equatable, Sendable {
    public struct Lamp: Equatable, Sendable {
        public var x: Int
        public var y: Int
        public var radius: Double
        public var edgeLight: Double
        public var litWithin: Double

        public init(x: Int, y: Int, radius: Double, edgeLight: Double, litWithin: Double = 0) {
            self.x = x
            self.y = y
            self.radius = radius
            self.edgeLight = edgeLight
            self.litWithin = litWithin
        }
    }

    public let width: Int
    public let height: Int
    private var blocks: [Bool]
    private var remembered: [Bool]
    var rememberedTiles: [Bool] { remembered }

    // Derived from blockers and the active lamps. Neither memory nor ambient affects it.
    private struct LightCache: Sendable {
        let sources: [Lamp]
        let values: [Double]
    }
    private var lightCache: LightCache?
    var cachedSources: [Lamp]? { lightCache?.sources }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.width == rhs.width && lhs.height == rhs.height &&
            lhs.blocks == rhs.blocks && lhs.remembered == rhs.remembered
    }

    mutating func cacheLight(from sources: [Lamp]) {
        guard lightCache?.sources != sources else { return }
        var values = Array(repeating: 0.0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                values[y * width + x] = directLight(x: x, y: y, lamps: sources, ambient: 0)
            }
        }
        lightCache = LightCache(sources: sources, values: values)
    }

    public init(width: Int, height: Int) {
        precondition(width > 0 && height > 0)
        self.width = width
        self.height = height
        let count = width * height
        blocks = Array(repeating: false, count: count)
        remembered = Array(repeating: false, count: count)
    }

    public func contains(_ x: Int, _ y: Int) -> Bool {
        x >= 0 && y >= 0 && x < width && y < height
    }

    public mutating func setBlocked(_ blocked: Bool, x: Int, y: Int) {
        guard contains(x, y) else { return }
        lightCache = nil
        blocks[y * width + x] = blocked
    }

    public func isBlocked(x: Int, y: Int) -> Bool {
        guard contains(x, y) else { return false }
        return blocks[y * width + x]
    }

    public func isRemembered(x: Int, y: Int) -> Bool {
        guard contains(x, y) else { return false }
        return remembered[y * width + x]
    }

    public mutating func remember(x: Int, y: Int) {
        guard contains(x, y) else { return }
        remembered[y * width + x] = true
    }

    /// Center-to-center line of sight. Off-map endpoints are not visible. Leaving the map blocks.
    public func hasLineOfSight(fromX ax: Int, fromY ay: Int, toX bx: Int, toY by: Int) -> Bool {
        guard contains(ax, ay), contains(bx, by) else { return false }
        if ax == bx && ay == by { return true }

        let dx = bx - ax
        let dy = by - ay
        let stepX = dx.signum()
        let stepY = dy.signum()
        let adx = abs(dx)
        let ady = abs(dy)
        var x = ax
        var y = ay
        // Odd crossing numerators represent (n + 1/2) / abs(delta). Cross multiply
        // rather than accumulating floating point times: exact corners stay exact in either direction.
        var crossX = 1
        var crossY = 1

        while x != bx || y != by {
            if ady == 0 || (adx != 0 && crossX * ady < crossY * adx) {
                crossX += 2
                x += stepX
            } else if adx == 0 || crossY * adx < crossX * ady {
                crossY += 2
                y += stepY
            } else {
                // The segment crosses a grid corner. Block when both side tiles are rock so a
                // diagonal seam cannot leak, and let a single corner be grazed.
                let sideA = isBlocked(x: x + stepX, y: y)
                let sideB = isBlocked(x: x, y: y + stepY)
                if sideA && sideB { return false }
                crossX += 2
                crossY += 2
                x += stepX
                y += stepY
            }
            if x == bx && y == by { break }
            if !contains(x, y) || isBlocked(x: x, y: y) { return false }
        }
        return true
    }

    /// Light after rock occlusion. 1 at a lamp, `edgeLight` at `radius`, 0 past it or behind rock.
    /// `ambient` is the open-ground floor; rock tiles get lamp light only.
    public func light(x: Int, y: Int, lamps: [Lamp], ambient: Double) -> Double {
        guard contains(x, y) else { return 0 }
        if let lightCache, lightCache.sources == lamps {
            return activeLight(x: x, y: y, ambient: ambient)
        }
        return directLight(x: x, y: y, lamps: lamps, ambient: ambient)
    }

    /// DarkSlice owns the active sources and keeps the cache populated.
    func activeLight(x: Int, y: Int, ambient: Double) -> Double {
        guard contains(x, y) else { return 0 }
        let floor = isBlocked(x: x, y: y) ? 0 : ambient
        return min(max(floor, lightCache!.values[y * width + x]), 1)
    }

    private func directLight(x: Int, y: Int, lamps: [Lamp], ambient: Double) -> Double {
        var value = isBlocked(x: x, y: y) ? 0.0 : ambient
        for lamp in lamps where lamp.radius > 0 {
            let dx = Double(x - lamp.x)
            let dy = Double(y - lamp.y)
            let dist = (dx * dx + dy * dy).squareRoot()
            if dist > lamp.radius { continue }
            guard hasLineOfSight(fromX: lamp.x, fromY: lamp.y, toX: x, toY: y) else { continue }
            let along = max(0, dist - lamp.litWithin) / max(0.0001, lamp.radius - lamp.litWithin)
            let contribution = 1 - (1 - lamp.edgeLight) * along
            if contribution > value { value = contribution }
        }
        return min(max(value, 0), 1)
    }

    /// RGBA window, one texel per tile. Row 0 is the south edge of the window (low scene y).
    /// R = propagated light, G = remembered, B = viewer line of sight, A = 255.
    /// The shader multiplies R by B (§12.4 "light × line of sight") unless the fallback ignores B.
    /// `originX` / `originY` is the window's north-west map tile. Texels outside the map are empty.
    public func windowBytes(originX: Int, originY: Int, tilesWide: Int, tilesHigh: Int,
                            viewerX: Int, viewerY: Int, lamps: [Lamp], ambient: Double) -> [UInt8] {
        guard tilesWide > 0, tilesHigh > 0 else { return [] }
        var bytes = [UInt8](repeating: 0, count: tilesWide * tilesHigh * 4)
        let southY = originY + tilesHigh - 1
        for ty in 0..<tilesHigh {
            let mapY = southY - ty
            for tx in 0..<tilesWide {
                let mapX = originX + tx
                let i = (ty * tilesWide + tx) * 4
                guard contains(mapX, mapY) else { bytes[i + 3] = 255; continue }
                let propagated = light(x: mapX, y: mapY, lamps: lamps, ambient: ambient)
                let los = hasLineOfSight(fromX: viewerX, fromY: viewerY, toX: mapX, toY: mapY)
                bytes[i] = Self.byte(propagated)
                bytes[i + 1] = isRemembered(x: mapX, y: mapY) ? 255 : 0
                bytes[i + 2] = los ? 255 : 0
                bytes[i + 3] = 255
            }
        }
        return bytes
    }

    private static func byte(_ unit: Double) -> UInt8 {
        UInt8((min(max(unit, 0), 1) * 255).rounded())
    }
}

/// Analytic vision cone (§12.4). Distances are tiles. `aim` is radians in a y-up frame, 0 along +x,
/// counterclockwise. The result is 1 inside, 0 outside, and falls across `softTiles` on the arc and
/// on both rays so a rotating cone does not stair-step. The fragment shader repeats this formula.
public enum VisionCone {
    public static func amount(dx: Double, dy: Double, aim: Double, halfAngle: Double,
                              radius: Double, softTiles: Double) -> Double {
        let dist = (dx * dx + dy * dy).squareRoot()
        if dist < 0.000_1 { return 1 }
        let diff = abs(atan2(sin(atan2(dy, dx) - aim), cos(atan2(dy, dx) - aim)))
        let angSoft = softTiles / dist
        let radial = 1 - smoothstep(radius - softTiles, radius + softTiles, dist)
        let angular = 1 - smoothstep(halfAngle - angSoft, halfAngle + angSoft, diff)
        return min(max(radial * angular, 0), 1)
    }

    /// GLSL `smoothstep`. Equal edges return 0 so a zero-width band stays closed.
    static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        let span = edge1 - edge0
        if span == 0 { return x < edge0 ? 0 : 1 }
        let t = min(max((x - edge0) / span, 0), 1)
        return t * t * (3 - 2 * t)
    }
}
