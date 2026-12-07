import Foundation

/// Maps a point on the device into the camera's own space.
///
/// The walk scene is the 750×369 safe-area frame with SpriteKit `.resizeFill`. On a phone
/// the view is a different size and the scale is not uniform, so a view point is not a scene
/// point. The stick ring is a camera child: it has to be placed with this mapping or it draws
/// away from the thumb. HUD hit testing stays in the safe area; this mapping is only the ring.
public struct ScreenMap: Equatable, Sendable {
    public var viewWidth: Double
    public var viewHeight: Double
    public var sceneWidth: Double
    public var sceneHeight: Double

    public init(viewWidth: Double, viewHeight: Double, sceneWidth: Double, sceneHeight: Double) {
        self.viewWidth = viewWidth
        self.viewHeight = viewHeight
        self.sceneWidth = sceneWidth
        self.sceneHeight = sceneHeight
    }

    /// View point (origin top-left, y down) to camera-local scene point (origin centre, y up).
    /// A zero scene size falls back to the view size, which is a scale of 1.
    public func cameraLocal(x: Double, y: Double) -> (x: Double, y: Double) {
        let sceneW = sceneWidth > 0 ? sceneWidth : max(viewWidth, 1)
        let sceneH = sceneHeight > 0 ? sceneHeight : max(viewHeight, 1)
        let viewW = viewWidth > 0 ? viewWidth : sceneW
        let viewH = viewHeight > 0 ? viewHeight : sceneH
        let scaleX = viewW / sceneW
        let scaleY = viewH / sceneH
        return ((x - viewW / 2) / scaleX, (viewH / 2 - y) / scaleY)
    }

    /// Stick pull in screen axes (x right, y down), in units of the ring radius.
    /// A finger that travels one radius of scene distance lands on the ring.
    public func stickDeflection(from originX: Double, _ originY: Double, to x: Double, _ y: Double, radius: Double) -> (dx: Double, dy: Double) {
        let origin = cameraLocal(x: originX, y: originY)
        let point = cameraLocal(x: x, y: y)
        let span = radius > 0 ? radius : 1
        return ((point.x - origin.x) / span, (origin.y - point.y) / span)
    }
}
