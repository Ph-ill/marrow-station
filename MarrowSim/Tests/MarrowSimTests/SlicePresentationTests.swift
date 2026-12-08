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

    func testCameraLocksToPlayerAndShowsVisitorFeetAndReadableBodyAtEveryAim() throws {
        let ui = try Repo.content().ui
        let tile = ui.camera.tilePt, actor = SlicePresentation.actorScale
        let radius = (ui.vision.cone.night.radius + ui.vision.coneSoftEdgeTiles) * tile
        for (width, height) in [(ui.frameWidth, ui.frameHeight)] {
            for zoom in [ui.camera.walkZoom.day, ui.camera.walkZoom.night] {
                for player in [TilePosition(x: 1232, y: 1264), .init(x: 1200.25, y: 987.75)] {
                    let camera = SlicePresentation.WalkCamera(player: player, zoom: zoom, width: width, height: height)
                    XCTAssertEqual(camera.center, player)
                    XCTAssertEqual(camera.screenPoint(player), .init(x: 0, y: 0))
                    let screen = CGRect(x: -width / 2, y: -height / 2, width: width, height: height)
                    for step in 0..<360 {
                        let aim = Double(step) * .pi / 180
                        let foot = camera.screenPoint(.init(x: player.x + cos(aim) * radius,
                                                            y: player.y + sin(aim) * radius))
                        // Feet and at least 15pt of the opaque body must remain visible.
                        // The head/canvas can clip at vertical aims on the configured frame.
                        XCTAssertTrue(screen.contains(CGPoint(x: foot.x, y: foot.y)))
                        let body = CGRect(x: foot.x - 13.5 * actor * zoom, y: foot.y,
                                          width: 27 * actor * zoom, height: 65 * actor * zoom)
                        let visibleBody = screen.intersection(body)
                        XCTAssertGreaterThanOrEqual(visibleBody.width, 20, "Readable body width, aim \(aim)")
                        XCTAssertGreaterThanOrEqual(visibleBody.height, 15, "Readable body height, aim \(aim)")
                    }
                    // Shader pixels and world-space foot-mask samples must share this mapping.
                    let transform = VisionViewportTransform(
                        sceneMin: SIMD2(Float(player.x - camera.width / 2), Float(player.y - camera.height / 2)),
                        sceneSize: SIMD2(Float(camera.width), Float(camera.height)),
                        viewportSize: SIMD2(Float(width * 3), Float(height * 3)))
                    let middle = transform.origin + SIMD2(Float(width * 1.5), Float(height * 1.5)) * transform.perPixel
                    XCTAssertEqual(Double(middle.x), player.x, accuracy: 0.001)
                    XCTAssertEqual(Double(middle.y), player.y, accuracy: 0.001)
                    let worldPixel = transform.origin + SIMD2(Float(width * 1.5 + 30), Float(height * 1.5 - 60)) * transform.perPixel
                    let screenPoint = camera.screenPoint(.init(x: Double(worldPixel.x), y: Double(worldPixel.y)))
                    XCTAssertEqual(screenPoint.x, 10, accuracy: 0.001)
                    XCTAssertEqual(screenPoint.y, 20, accuracy: 0.001)
                    // A scene-level HUD follows the camera and uses its scale to cancel zoom.
                    let hudPoint = TilePosition(x: player.x + 96 * camera.scale,
                                                y: player.y - 64 * camera.scale)
                    let hudScreen = camera.screenPoint(hudPoint)
                    XCTAssertEqual(hudScreen.x, 96, accuracy: 0.001)
                    XCTAssertEqual(hudScreen.y, -64, accuracy: 0.001)
                }
            }
        }
    }

    func testVisionWindowFollowsZoomedCameraAndIncludesFeetBelowVisibleTallSprites() throws {
        let ui = try Repo.content().ui
        let tilePt = ui.camera.tilePt, rows = 96
        let overhang = 80 * SlicePresentation.actorScale
        for (width, height) in [(ui.frameWidth, ui.frameHeight)] {
            let camera = SlicePresentation.WalkCamera(player: .init(x: 1232, y: 1264),
                                                      zoom: ui.camera.walkZoom.night, width: width, height: height)
            let cx = camera.center.x, cy = camera.center.y
            let window = SlicePresentation.visionWindow(cameraX: cx, cameraY: cy, width: camera.width, height: camera.height,
                                                       tilePt: tilePt, arenaRows: rows, spriteOverhang: overhang)
            for x in [cx - camera.width / 2, cx + camera.width / 2] {
                for y in [cy + camera.height / 2, cy - camera.height / 2, cy - camera.height / 2 - overhang + 1] {
                    let foot = SlicePresentation.footTile(sceneX: x, sceneY: y, tilePt: tilePt, arenaRows: rows)
                    XCTAssertTrue(window.contains(x: foot.x, y: foot.y), "Visible sprite has no foot texel")
                }
            }
        }
    }
}
