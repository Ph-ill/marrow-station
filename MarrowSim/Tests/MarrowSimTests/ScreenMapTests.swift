import XCTest
@testable import MarrowSim

final class ScreenMapTests: XCTestCase {
    /// iPhone 12 landscape, scene locked to the 750×369 frame. A touch at view (80, 320)
    /// used to be drawn at (-342, -125) because the view point was treated as a scene point.
    func testResizeFillPutsTheStickUnderTheThumb() {
        let map = ScreenMap(viewWidth: 844, viewHeight: 390, sceneWidth: 750, sceneHeight: 369)
        let point = map.cameraLocal(x: 80, y: 320)
        XCTAssertEqual(point.x, -342 * 750 / 844, accuracy: 1e-9)
        XCTAssertEqual(point.y, -125 * 369 / 390, accuracy: 1e-9)
    }

    func testEqualSizesLeaveAViewPointAsAScenePoint() {
        let map = ScreenMap(viewWidth: 750, viewHeight: 369, sceneWidth: 750, sceneHeight: 369)
        let point = map.cameraLocal(x: 80, y: 320)
        XCTAssertEqual(point.x, 80 - 375, accuracy: 1e-9)
        XCTAssertEqual(point.y, 184.5 - 320, accuracy: 1e-9)
    }

    func testAFingerMoveOfOneSceneRadiusIsFullDeflection() {
        let map = ScreenMap(viewWidth: 844, viewHeight: 390, sceneWidth: 750, sceneHeight: 369)
        let radius = 48.0
        let scaleX = 844.0 / 750.0
        let pull = map.stickDeflection(from: 400, 200, to: 400 + radius * scaleX, 200, radius: radius)
        XCTAssertEqual(pull.dx, 1, accuracy: 1e-9)
        XCTAssertEqual(pull.dy, 0, accuracy: 1e-9)
    }
}
