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

    public static func cameraOffset(aim: Double, tilePt: Double, width: Double, height: Double) -> TilePosition {
        let lookAhead = 3 * tilePt
        // Leave room for the player and controls even on a short landscape viewport.
        let xLimit = max(0, width / 2 - 64)
        let yLimit = max(0, height / 2 - 64)
        return TilePosition(x: max(-xLimit, min(xLimit, cos(aim) * lookAhead)),
                            y: max(-yLimit, min(yLimit, sin(aim) * lookAhead)))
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
