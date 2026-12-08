// Run: swiftc Render/VisionShadowMap.swift scripts/lighting-check/main.swift -o /tmp/vision-shadows && /tmp/vision-shadows
import Foundation

func close(_ a: Double, _ b: Double, _ message: String) {
    precondition(abs(a - b) < 0.00001, "\(message): \(a) != \(b)")
}
var blocked = [Bool](repeating: false, count: 32 * 32)
for y in 0..<32 { blocked[y * 32 + 10] = true }
let wall = VisionShadowMap(width: 32, height: 32, blocked: blocked)
let origin = SIMD2(5.25, 12.75)
// A continuous vertical face must have the same plane at every angle, independent of the tile
// the ray enters. These non-grid-aligned origins catch accidental centre-to-centre casting.
for i in -100...100 {
    let angle = Double(i) * 0.007
    let hit = wall.cast(from: origin, direction: SIMD2(cos(angle), sin(angle)))
    precondition(hit.axis == 85)
    close(hit.plane, 4.75, "wall plane")
    close(hit.distance, 4.75 / cos(angle), "exact face intersection")
}
let packed = wall.row(from: origin)
precondition(packed.count == VisionShadowMap.rowWidth * 4)
precondition(Array(packed[0..<4]) == Array(packed[VisionShadowMap.samples * 4..<(VisionShadowMap.samples + 1) * 4]))
precondition(Array(packed.suffix(4)) == Array(packed[4..<8]))
let decoded = Double(Int(packed[4]) * 256 + Int(packed[5])) * VisionShadowMap.reach / 65535
precondition(abs(decoded - 4.75) <= VisionShadowMap.reach / 65535)
// Tile-boundary axis rays must not produce NaNs; closed diagonal seams cannot leak.
let axis = wall.cast(from: SIMD2(5, 12), direction: SIMD2(1, 0))
close(axis.distance, 5, "axis boundary")
var seam = [Bool](repeating: false, count: 16)
seam[1 * 4 + 2] = true; seam[2 * 4 + 1] = true
let diagonal = VisionShadowMap(width: 4, height: 4, blocked: seam)
close(diagonal.cast(from: SIMD2(1.5, 1.5), direction: SIMD2(1 / sqrt(2), 1 / sqrt(2))).distance,
      sqrt(0.5), "closed diagonal seam")
let outside = wall.cast(from: SIMD2(-1, 0), direction: SIMD2(1, 0))
close(outside.distance, 0, "outside world")
let solid = wall.cast(from: SIMD2(10.5, 12), direction: SIMD2(1, 0))
close(solid.distance, 0, "inside wall")
let empty = VisionShadowMap(width: 100, height: 100, blocked: [Bool](repeating: false, count: 10000))
precondition(empty.cast(from: SIMD2(50, 50), direction: SIMD2(1, 0)).axis == 0)
// Exponential fade composes identically across frame rates and fades in and out without overshoot.
var sixty = 0.0, thirty = 0.0
for _ in 0..<60 { sixty = VisionFade.advance(sixty, toward: 1, dt: 1.0 / 60) }
for _ in 0..<30 { thirty = VisionFade.advance(thirty, toward: 1, dt: 1.0 / 30) }
close(sixty, thirty, "frame-rate independent fade")
let fading = VisionFade.advance(1, toward: 0, dt: 1.0 / 60)
precondition(fading > 0 && fading < 1)
close(VisionFade.advance(0.5, toward: 1, dt: -1), 0.5, "negative dt")
print("PASS: polar face geometry, packed depth, wrap guards, diagonal seams, bounds, fade timing")
