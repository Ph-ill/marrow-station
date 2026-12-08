import Foundation

/// Screen geometry shared by the slice presentation and its headless tests. Scene coordinates
/// are y-up; map coordinates are y-down. This does not affect the fixed-tick simulation.
public enum SlicePresentation {
    /// Both actors use the same pixel scale so the Visitor stays taller than the player.
    public static let actorScale = 2.0

    public struct ActorPose: Equatable, Sendable {
        public let position: TilePosition
        public let foot: TilePoint
    }

    /// Interpolate the picture, but sample vision at the current simulation foot. In particular,
    /// crossing a tile edge must not freeze a Visitor whose picture still samples the dark tile.
    public static func pose(at current: TilePosition, from previous: TilePosition? = nil,
                            interpolation: Double = 1) -> ActorPose {
        let previous = previous ?? current
        let t = min(1, max(0, interpolation))
        return ActorPose(position: TilePosition(x: previous.x + (current.x - previous.x) * t,
                                               y: previous.y + (current.y - previous.y) * t),
                         foot: footTile(mapPosition: current))
    }

    /// Back to front, with input order breaking equal-foot ties. Use these ranks for both the
    /// sprite depths and the coverage mask; SpriteKit may ignore sibling insertion order.
    public static func depthOrder(sceneYs: [Double]) -> [Int] {
        sceneYs.indices.sorted {
            sceneYs[$0] == sceneYs[$1] ? $0 < $1 : sceneYs[$0] > sceneYs[$1]
        }
    }

    /// Magnification is content zoom; SpriteKit camera scale is its reciprocal. The centre
    /// is the player's drawn foot, independent of aim and previous camera positions.
    public struct WalkCamera {
        public let center: TilePosition
        public let scale: Double
        public let width: Double
        public let height: Double

        public init(player: TilePosition, zoom: Double, width: Double, height: Double) {
            precondition(zoom > 0)
            center = player
            scale = 1 / zoom
            self.width = width * scale
            self.height = height * scale
        }

        public func screenPoint(_ scene: TilePosition) -> TilePosition {
            TilePosition(x: (scene.x - center.x) / scale, y: (scene.y - center.y) / scale)
        }
    }

    public static func footTile(sceneX: Double, sceneY: Double, tilePt: Double, arenaRows: Int) -> TilePoint {
        TilePoint(x: Int(floor(sceneX / tilePt)), y: Int(floor(Double(arenaRows) - sceneY / tilePt)))
    }

    public static func footTile(mapPosition: TilePosition) -> TilePoint {
        TilePoint(x: Int(floor(mapPosition.x)), y: Int(floor(mapPosition.y)))
    }

    public static func visionWindow(cameraX: Double, cameraY: Double, width: Double, height: Double,
                                    tilePt: Double, arenaRows: Int, spriteOverhang: Double) -> TileRect {
        let center = footTile(sceneX: cameraX, sceneY: cameraY, tilePt: tilePt, arenaRows: arenaRows)
        let halfW = Int(ceil(width / tilePt / 2)) + 2
        let halfH = Int(ceil(height / tilePt / 2)) + 2
        // A tall sprite can be on screen while its foot is south of the viewport. Include that
        // foot in the light/LOS texture, or the composite hides the visible part of the sprite.
        let extraSouth = max(0, Int(ceil(spriteOverhang / tilePt)) - 2)
        return TileRect(x: center.x - halfW, y: center.y - halfH,
                        width: halfW * 2 + 1, height: halfH * 2 + 1 + extraSouth)
    }
}
