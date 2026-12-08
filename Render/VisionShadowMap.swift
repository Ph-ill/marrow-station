import Foundation

/// Render-only polar shadow map. Coordinates are continuous, y-up tiles. No simulation rules
/// depend on this approximation. A ray records the first solid tile's *face plane*, not a tile's
/// visibility, so the fragment shader can intersect that plane at its own exact angle.
struct VisionShadowMap {
    static let samples = 1024
    static let rowWidth = samples + 2 // wrap guards: last ray, all rays, first ray
    static let reach = 24.0
    static let maxSteps = 72 // > reach * sqrt(2) + 2; bounded even for malformed input
    static let lampLimit = 6

    struct Hit {
        let distance: Double
        let plane: Double // unsigned axial distance from the light to the face
        let axis: UInt8   // 0 = no hit, 85 = x plane, 170 = y plane
    }

    let width: Int
    let height: Int
    let blocked: [Bool] // row zero is SOUTH, unlike the simulation grid

    init(width: Int, height: Int, blocked: [Bool]) {
        precondition(width > 0 && height > 0 && blocked.count == width * height)
        self.width = width
        self.height = height
        self.blocked = blocked
    }

    private func solid(_ x: Int, _ y: Int) -> Bool {
        x < 0 || y < 0 || x >= width || y >= height || blocked[y * width + x]
    }

    func cast(from origin: SIMD2<Double>, direction: SIMD2<Double>) -> Hit {
        var x = Int(floor(origin.x)), y = Int(floor(origin.y))
        if solid(x, y) { return Hit(distance: 0, plane: 0, axis: 85) }
        let dx = direction.x, dy = direction.y
        let sx = dx >= 0 ? 1 : -1, sy = dy >= 0 ? 1 : -1
        let stepX = abs(dx) > 1e-12 ? 1 / abs(dx) : Double.infinity
        let stepY = abs(dy) > 1e-12 ? 1 / abs(dy) : Double.infinity
        var tx = (dx >= 0 ? Double(x + 1) - origin.x : origin.x - Double(x)) * stepX
        var ty = (dy >= 0 ? Double(y + 1) - origin.y : origin.y - Double(y)) * stepY
        // Zero direction on a tile boundary must not produce 0 * infinity = NaN.
        if !stepX.isFinite { tx = .infinity }
        if !stepY.isFinite { ty = .infinity }
        for _ in 0..<Self.maxSteps {
            let distance = min(tx, ty)
            if distance > Self.reach { break }
            let axis: UInt8
            if abs(tx - ty) < 1e-10 {
                // Close diagonal seams, just as the solid geometry does. A single corner may graze.
                if solid(x + sx, y) && solid(x, y + sy) {
                    return Hit(distance: distance, plane: distance * abs(dx), axis: 85)
                }
                x += sx; y += sy; tx += stepX; ty += stepY
                axis = 85
            } else if tx < ty {
                x += sx; tx += stepX; axis = 85
            } else {
                y += sy; ty += stepY; axis = 170
            }
            if solid(x, y) {
                return Hit(distance: distance, plane: distance * abs(axis == 85 ? dx : dy), axis: axis)
            }
        }
        return Hit(distance: Self.reach, plane: Self.reach, axis: 0)
    }

    func row(from origin: SIMD2<Double>) -> [UInt8] {
        var bytes = [UInt8](repeating: 255, count: Self.rowWidth * 4)
        for i in 0..<Self.samples {
            let angle = Double(i) * (2 * .pi / Double(Self.samples))
            let hit = cast(from: origin, direction: SIMD2(cos(angle), sin(angle)))
            let depth = Int((min(Self.reach, max(0, hit.plane)) / Self.reach * 65535).rounded())
            let at = (i + 1) * 4
            bytes[at] = UInt8(depth >> 8)
            bytes[at + 1] = UInt8(depth & 255)
            bytes[at + 2] = hit.axis
        }
        bytes.replaceSubrange(0..<4, with: Array(bytes[Self.samples * 4..<(Self.samples + 1) * 4]))
        bytes.replaceSubrange((Self.samples + 1) * 4..<(Self.samples + 2) * 4, with: Array(bytes[4..<8]))
        return bytes
    }
}

/// Exponential response is frame-rate independent, has no overshoot, and never changes sim state.
enum VisionFade {
    static func advance(_ value: Double, toward target: Double, dt: Double) -> Double {
        value + (target - value) * (1 - exp(-max(0, min(dt, 0.1)) / 0.075))
    }
}
