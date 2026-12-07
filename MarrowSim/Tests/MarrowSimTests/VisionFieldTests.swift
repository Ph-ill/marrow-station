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

        XCTAssertFalse(field.hasLineOfSight(fromX: 1, fromY: 1, toX: 0, toY: 0))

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

    func testShallowCornerGrazingIsSymmetric() {
        var field = VisionField(width: 8, height: 4)
        field.setBlocked(true, x: 5, y: 1)
        XCTAssertTrue(field.hasLineOfSight(fromX: 0, fromY: 0, toX: 6, toY: 2))
        XCTAssertTrue(field.hasLineOfSight(fromX: 6, fromY: 2, toX: 0, toY: 0))
        for y in 0..<4 {
            for x in 0..<8 where !field.isBlocked(x: x, y: y) {
                XCTAssertEqual(field.hasLineOfSight(fromX: 0, fromY: 0, toX: x, toY: y),
                               field.hasLineOfSight(fromX: x, fromY: y, toX: 0, toY: 0))
            }
        }
    }

    func testUnlitDiagonalNeighborIsPerceivedAndRemembered() throws {
        let tuning = try Content.load(from: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("data")).ui.vision
        var field = VisionField(width: 32, height: 16)
        let los = field.hasLineOfSight(fromX: 12, fromY: 8, toX: 13, toY: 7)
        let light = field.light(x: 13, y: 7, lamps: [], ambient: 0)
        XCTAssertEqual(light, 0)
        XCTAssertEqual(VisionCone.amount(dx: 1, dy: 1, aim: -.pi / 2,
                                        halfAngle: tuning.cone.night.halfAngle,
                                        radius: tuning.cone.night.radius, softTiles: tuning.coneSoftEdgeTiles), 0)
        if VisionRules.perceived(light: light, distance: Double(2).squareRoot(), los: los, tuning: tuning) {
            field.remember(x: 13, y: 7)
        }
        XCTAssertTrue(field.isRemembered(x: 13, y: 7))
        XCTAssertFalse(VisionRules.perceived(light: 0, distance: Double(2).squareRoot(), los: false, tuning: tuning))
    }

    func testDimLampPixelBlendsContinuouslyAsConeRimCrosses() {
        var previous = 0.4
        for step in 0...1000 {
            let aim = -0.3 + Double(step) * 0.0006
            let cone = VisionCone.amount(dx: 3 * cos(0.5), dy: 3 * sin(0.5), aim: aim,
                                         halfAngle: 0.5, radius: 6, softTiles: 0.6)
            let brightness = VisionRules.brightness(light: 0.4, cone: cone)
            XCTAssertGreaterThanOrEqual(brightness, previous)
            XCTAssertLessThan(brightness - previous, 0.003)
            previous = brightness
        }
        XCTAssertEqual(previous, 0.85, accuracy: 0.001)
    }

    func testTextureCopyRejectsShortAndNullBuffersAndPreservesTail() {
        let bytes = Array(UInt8(1)...UInt8(24)) // 3 x 2 RGBA
        let pointer = UnsafeMutableRawPointer.allocate(byteCount: 32, alignment: 1)
        defer { pointer.deallocate() }
        for length in [0, 11, 12, 23, 24, 32] {
            pointer.initializeMemory(as: UInt8.self, repeating: 99, count: 32)
            XCTAssertEqual(VisionTextureCopy.copy(bytes, to: pointer, length: length), length >= 24)
            let result = Array(UnsafeBufferPointer(start: pointer.assumingMemoryBound(to: UInt8.self), count: 32))
            XCTAssertEqual(result, length >= 24 ? bytes + Array(repeating: 99, count: 8) : Array(repeating: 99, count: 32))
        }
        XCTAssertFalse(VisionTextureCopy.copy(bytes, to: nil, length: 24))
    }

    func testMeasurementExpirySlowFramesAndModeEpoch() {
        var metrics = VisionMeasurements()
        for id in 0..<20 { metrics.record(id: id, epoch: 0, time: 1, milliseconds: 1, succeeded: true) }
        XCTAssertEqual(metrics.average(at: 1), 1)
        XCTAssertNil(metrics.average(at: 1.3))
        metrics.record(id: 20, epoch: 0, time: 1, milliseconds: 150, succeeded: true)
        XCTAssertGreaterThan(metrics.average(at: 1)!, 1.5)
        metrics.record(id: 21, epoch: 0, time: 1, milliseconds: 0, succeeded: true)
        XCTAssertNil(metrics.average(at: 1))
        metrics.reset()
        for id in 22..<42 { metrics.record(id: id, epoch: 0, time: 2, milliseconds: 1, succeeded: true) }
        XCTAssertNil(metrics.average(at: 2))
        for id in 42..<62 { metrics.record(id: id, epoch: 1, time: 2, milliseconds: 1, succeeded: true) }
        XCTAssertEqual(metrics.average(at: 2), 1)
        metrics.record(id: 62, epoch: 1, time: 2, milliseconds: 1, succeeded: false)
        XCTAssertNil(metrics.average(at: 2))
        XCTAssertEqual(metrics.failedBuffers, 1)
    }

    func testFramebufferTransformUsesBothScalesOriginsAndSignedY() {
        let transform = VisionViewportTransform(sceneMin: SIMD2(100, 200), sceneSize: SIMD2(160, 120),
                                                viewportOrigin: SIMD2(6, 4), viewportSize: SIMD2(480, 240))
        XCTAssertEqual(transform.origin + SIMD2(6, 4) * transform.perPixel, SIMD2(100, 320))
        XCTAssertEqual(transform.origin + SIMD2(486, 244) * transform.perPixel, SIMD2(260, 200))
        XCTAssertEqual(transform.origin + SIMD2(246, 124) * transform.perPixel, SIMD2(180, 260))
    }

    /// Mirrors `VisionField.windowBytes`: row 0 is the south edge, `originY` is the north-west tile.
    private func texel(_ bytes: [UInt8], x: Int, y: Int, wide: Int, high: Int, originY: Int = 0) -> (light: Int, remembered: Int, los: Int) {
        let ty = (originY + high - 1) - y
        let i = (ty * wide + x) * 4
        return (Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2]))
    }
}
