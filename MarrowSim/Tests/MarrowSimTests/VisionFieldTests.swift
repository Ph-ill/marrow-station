import XCTest
@testable import MarrowSim

final class VisionFieldTests: XCTestCase {
    func testOrthogonalWallBlocksTheFarSideAndNotItsOwnFace() {
        var field = VisionField(width: 12, height: 5)
        for y in 0..<5 { field.setBlocked(true, x: 5, y: y) }

        XCTAssertTrue(field.hasLineOfSight(fromX: 2, fromY: 2, toX: 5, toY: 2), "the wall face is visible")
        XCTAssertFalse(field.hasLineOfSight(fromX: 2, fromY: 2, toX: 7, toY: 2), "the tile past the wall is not")
        XCTAssertTrue(field.hasLineOfSight(fromX: 2, fromY: 2, toX: 4, toY: 2))
    }

    func testDiagonalSeamDoesNotLeak() {
        var field = VisionField(width: 4, height: 4)
        field.setBlocked(true, x: 1, y: 0)
        field.setBlocked(true, x: 0, y: 1)
        XCTAssertFalse(field.hasLineOfSight(fromX: 0, fromY: 0, toX: 1, toY: 1))

        var grazed = VisionField(width: 4, height: 4)
        grazed.setBlocked(true, x: 1, y: 0)
        XCTAssertTrue(grazed.hasLineOfSight(fromX: 0, fromY: 0, toX: 1, toY: 1), "one corner may be grazed")
    }

    func testLampLightStopsAtRock() {
        var field = VisionField(width: 20, height: 5)
        for y in 0..<5 { field.setBlocked(true, x: 5, y: y) }
        let lamp = VisionField.Lamp(x: 8, y: 2, radius: 4, edgeLight: 0.4)

        XCTAssertEqual(field.light(x: 8, y: 2, lamps: [lamp], ambient: 0), 1, accuracy: 0.001)
        XCTAssertEqual(field.light(x: 12, y: 2, lamps: [lamp], ambient: 0), 0.4, accuracy: 0.001)
        XCTAssertEqual(field.light(x: 13, y: 2, lamps: [lamp], ambient: 0), 0, accuracy: 0.001)
        XCTAssertGreaterThan(field.light(x: 6, y: 2, lamps: [lamp], ambient: 0), 0, "open tiles toward the wall are lit")
        XCTAssertGreaterThan(field.light(x: 5, y: 2, lamps: [lamp], ambient: 0), 0, "the near face of the wall is lit")
        XCTAssertEqual(field.light(x: 4, y: 2, lamps: [lamp], ambient: 0), 0, accuracy: 0.001, "no light past the wall")
        XCTAssertEqual(field.light(x: 2, y: 2, lamps: [lamp], ambient: 0), 0, accuracy: 0.001)
    }

    func testWindowBytesSplitLightFromViewerLineOfSight() {
        var field = VisionField(width: 12, height: 5)
        for y in 0..<5 { field.setBlocked(true, x: 5, y: y) }
        field.remember(x: 2, y: 2)
        let lamp = VisionField.Lamp(x: 8, y: 2, radius: 6, edgeLight: 0.4)
        let bytes = field.windowBytes(originX: 0, originY: 0, tilesWide: 12, tilesHigh: 5,
                                      viewerX: 2, viewerY: 2, lamps: [lamp], ambient: 0)

        let west = texel(bytes, x: 2, y: 2, wide: 12, high: 5)
        XCTAssertEqual(west.light, 0)
        XCTAssertEqual(west.los, 255)
        XCTAssertEqual(west.remembered, 255)

        let far = texel(bytes, x: 7, y: 2, wide: 12, high: 5)
        XCTAssertGreaterThan(far.light, 0, "the lamp still lights its own side")
        XCTAssertEqual(far.los, 0, "the viewer cannot see through the wall")

        let face = texel(bytes, x: 5, y: 2, wide: 12, high: 5)
        XCTAssertEqual(face.los, 255)
        XCTAssertGreaterThan(face.light, 0)
    }

    func testConeIsFullInsideZeroOutsideAndHalfOnTheSoftEdge() {
        let half = 30.0 * Double.pi / 180
        let soft = 0.6
        XCTAssertEqual(VisionCone.amount(dx: 0, dy: 0, aim: 0, halfAngle: half, radius: 6, softTiles: soft), 1)
        XCTAssertEqual(VisionCone.amount(dx: 3, dy: 0, aim: 0, halfAngle: half, radius: 6, softTiles: soft), 1, accuracy: 0.001)
        XCTAssertEqual(VisionCone.amount(dx: 6, dy: 0, aim: 0, halfAngle: half, radius: 6, softTiles: soft), 0.5, accuracy: 0.02)
        XCTAssertEqual(VisionCone.amount(dx: 8, dy: 0, aim: 0, halfAngle: half, radius: 6, softTiles: soft), 0, accuracy: 0.001)
        XCTAssertEqual(VisionCone.amount(dx: 0, dy: 3, aim: 0, halfAngle: half, radius: 6, softTiles: soft), 0, accuracy: 0.001)

        // A point on the angular soft edge. Turning the aim toward it raises the value; it does not pop.
        let dist = 3.0
        let onEdge = VisionCone.amount(dx: dist * cos(half), dy: dist * sin(half), aim: 0,
                                       halfAngle: half, radius: 6, softTiles: soft)
        let turned = VisionCone.amount(dx: dist * cos(half), dy: dist * sin(half), aim: 0.05,
                                       halfAngle: half, radius: 6, softTiles: soft)
        XCTAssertEqual(onEdge, 0.5, accuracy: 0.05)
        XCTAssertGreaterThan(turned, onEdge + 0.05)
        XCTAssertLessThan(turned, 1)
    }

    /// Mirrors `VisionField.windowBytes`: row 0 is the south edge, `originY` is the north-west tile.
    private func texel(_ bytes: [UInt8], x: Int, y: Int, wide: Int, high: Int, originY: Int = 0) -> (light: Int, remembered: Int, los: Int) {
        let ty = (originY + high - 1) - y
        let i = (ty * wide + x) * 4
        return (Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2]))
    }
}
