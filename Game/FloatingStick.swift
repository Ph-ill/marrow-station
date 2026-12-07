import MarrowSim
import SpriteKit
import UIKit

/// The walk-mode left-thumb stick (§11.2): a drag that starts in the stick zone spawns it under the thumb.
/// Nodes live under the camera so the stick stays fixed on screen while the world scrolls.
final class FloatingStick {
    static let radius: CGFloat = 48
    let deadZone: CGFloat = 0.12

    private(set) weak var touch: UITouch?
    /// Unit-length-or-less stick deflection in screen axes (x right, y down), matching map axes.
    private(set) var vector = CGVector.zero

    private let base: SKShapeNode
    private let knob: SKShapeNode
    private var origin = CGPoint.zero

    init(palette: Palette) {
        base = SKShapeNode(circleOfRadius: Self.radius)
        base.fillColor = palette.color("steel", alpha: 0.25)
        base.strokeColor = palette.color("steel_hi", alpha: 0.6)
        base.lineWidth = 2
        knob = SKShapeNode(circleOfRadius: 22)
        knob.fillColor = palette.color("bone", alpha: 0.7)
        knob.strokeColor = .clear
        base.addChild(knob)
        base.zPosition = 100
        base.isHidden = true
    }

    func attach(to camera: SKCameraNode) {
        base.removeFromParent()
        camera.addChild(base)
    }

    var isActive: Bool { touch != nil }

    func begin(_ touch: UITouch, in view: SKView) {
        self.touch = touch
        origin = touch.location(in: view)
        vector = .zero
        knob.position = .zero
        base.position = Self.cameraPoint(origin, in: view)
        base.isHidden = false
    }

    func move(in view: SKView) {
        guard let touch else { return }
        let p = touch.location(in: view)
        let pull = Self.screenMap(for: view).stickDeflection(
            from: Double(origin.x), Double(origin.y),
            to: Double(p.x), Double(p.y),
            radius: Double(Self.radius))
        var dx = pull.dx
        var dy = pull.dy
        let length = (dx * dx + dy * dy).squareRoot()
        if length > 1 {
            dx /= length
            dy /= length
        }
        knob.position = CGPoint(x: dx * Self.radius, y: -dy * Self.radius)
        vector = length < deadZone ? .zero : CGVector(dx: dx, dy: dy)
    }

    func end() {
        touch = nil
        vector = .zero
        base.isHidden = true
    }

    /// View points (origin top-left, y down) to camera-local scene points (origin centre, y up).
    /// `.resizeFill` stretches the 750×369 scene to the view, so the two axes scale independently.
    private static func cameraPoint(_ p: CGPoint, in view: SKView) -> CGPoint {
        let mapped = screenMap(for: view).cameraLocal(x: Double(p.x), y: Double(p.y))
        return CGPoint(x: mapped.x, y: mapped.y)
    }

    private static func screenMap(for view: SKView) -> ScreenMap {
        let sceneSize = view.scene?.size ?? view.bounds.size
        return ScreenMap(viewWidth: Double(view.bounds.width), viewHeight: Double(view.bounds.height),
                         sceneWidth: Double(sceneSize.width), sceneHeight: Double(sceneSize.height))
    }
}
