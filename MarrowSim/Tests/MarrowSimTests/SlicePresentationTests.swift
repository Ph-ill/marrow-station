import XCTest
@testable import MarrowSim

final class SlicePresentationTests: XCTestCase {
    func testFootTileUsesMapFloorAtExactSceneRowBoundaries() {
        for y in 0...96 {
            let sceneY = Double(96 - y) * 32
            XCTAssertEqual(SlicePresentation.footTile(sceneX: 1216, sceneY: sceneY, tilePt: 32, arenaRows: 96),
                           TilePoint(x: 38, y: y))
            XCTAssertEqual(SlicePresentation.footTile(sceneX: 1216, sceneY: sceneY + 0.001, tilePt: 32, arenaRows: 96).y, y - 1)
            XCTAssertEqual(SlicePresentation.footTile(sceneX: 1216, sceneY: sceneY - 0.001, tilePt: 32, arenaRows: 96).y, y)
        }
    }

    func testInterpolatedVisitorKeepsCurrentVisionFootAcrossTileBoundaries() {
        let previous = TilePosition(x: 41.999, y: 52.001)
        let current = TilePosition(x: 42.015, y: 51.985)
        let pose = SlicePresentation.pose(at: current, from: previous, interpolation: 0.02)
        XCTAssertLessThan(pose.position.x, 42)
        XCTAssertGreaterThan(pose.position.y, 52)
        XCTAssertEqual(pose.foot, TilePoint(x: 42, y: 51))
        // The simulation watches this current foot, even while the drawn foot is in the old tile.
        XCTAssertNotEqual(pose.foot, SlicePresentation.footTile(mapPosition: pose.position))
        XCTAssertEqual(SlicePresentation.pose(at: current, from: previous, interpolation: 0).position, previous)
        XCTAssertEqual(SlicePresentation.pose(at: current, from: previous, interpolation: 1).position, current)
        XCTAssertEqual(SlicePresentation.pose(at: current, interpolation: 0).position, current, "Spawn/restart must not interpolate from a previous encounter")
        XCTAssertEqual(SlicePresentation.pose(at: current, from: current, interpolation: 0.3).position, current, "Watching freezes the picture")
    }

    func testEqualFootDepthsHaveOneDeterministicSpriteAndMaskOrder() {
        // Lamp, player and Visitor share a row; a fourth actor stands farther north.
        let order = SlicePresentation.depthOrder(sceneYs: [1264, 1264, 1264, 1300])
        XCTAssertEqual(order, [3, 0, 1, 2])
        XCTAssertEqual(order.last, 2, "The same Visitor silhouette must win in the draw and the mask")
        XCTAssertEqual(SlicePresentation.depthOrder(sceneYs: [1264, 1263, 1264, 1300]), [3, 0, 2, 1])
    }

    func testLookingAroundKeepsWatchedVisitorOnSmallLandscapeScreen() {
        let scale = SlicePresentation.actorScale
        // The player's opaque body is 47 px high; the Visitor's is 65 before scaling.
        XCTAssertGreaterThan(65 * scale, 47 * scale)
        for step in 0..<72 {
            let aim = Double(step) * .pi / 36
            let offset = SlicePresentation.cameraOffset(aim: aim, tilePt: 32, width: 568, height: 320)
            // Just inside the cone's soft outer edge, where looking already stops the Visitor.
            let footX = cos(aim) * 6.45 * 32 - offset.x
            let footY = sin(aim) * 6.45 * 32 - offset.y
            let body = CGRect(x: footX - 13 * scale, y: footY, width: 27 * scale, height: 65 * scale)
            let visible = body.intersection(CGRect(x: -284, y: -160, width: 568, height: 320))
            XCTAssertGreaterThan(visible.width, 24, "aim \(aim)")
            XCTAssertGreaterThan(visible.height, 32, "aim \(aim)")
        }
    }

    func testVisionWindowFollowsCameraAndIncludesFeetBelowVisibleTallSprites() {
        let tilePt = 32.0, rows = 96, width = 568.0, height = 320.0
        let overhang = 80 * SlicePresentation.actorScale
        let player = TilePosition(x: 38.5, y: 56.5)
        for aim in [0.0, Double.pi / 2, Double.pi, -Double.pi / 2] {
            let offset = SlicePresentation.cameraOffset(aim: aim, tilePt: tilePt, width: width, height: height)
            let cx = player.x * tilePt + offset.x
            let cy = (Double(rows) - player.y) * tilePt + offset.y
            let window = SlicePresentation.visionWindow(cameraX: cx, cameraY: cy, width: width, height: height,
                                                       tilePt: tilePt, arenaRows: rows, spriteOverhang: overhang)
            for x in [cx - width / 2, cx + width / 2] {
                for y in [cy + height / 2, cy - height / 2, cy - height / 2 - overhang + 1] {
                    let foot = SlicePresentation.footTile(sceneX: x, sceneY: y, tilePt: tilePt, arenaRows: rows)
                    XCTAssertTrue(window.contains(x: foot.x, y: foot.y), "Visible sprite has no foot texel at aim \(aim)")
                }
            }
        }
    }
}
