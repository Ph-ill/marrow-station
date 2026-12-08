import Foundation

public enum Terrain: UInt8, Sendable {
    case ground, rock, impassable
}

public enum TileFeature: UInt8, Sendable {
    case none, ferriteOre, calcite, tallow, hab, hatch, gland

    init?(resource: String) {
        switch resource {
        case "ferrite_ore": self = .ferriteOre
        case "calcite": self = .calcite
        case "tallow": self = .tallow
        default: return nil
        }
    }
}

/// The static map from `map.json` as flat arrays (§12.3). Coordinates are tiles: x right, y down, origin top-left.
public struct TileGrid: Sendable {
    public let width: Int
    public let height: Int
    /// Index 0 is the map's default zone; later `map.zones` entries override earlier ones where they overlap.
    public let zoneIDs: [String]
    private var zoneIndex: [UInt8]
    private var terrains: [Terrain]
    private var features: [TileFeature]
    private var buildingIDs: [Int]

    public init(content: Content) {
        let map = content.map
        width = map.width
        height = map.height
        zoneIDs = [map.defaultZone.id] + map.zones.map(\.id)
        let count = width * height
        zoneIndex = Array(repeating: 0, count: count)
        terrains = Array(repeating: .ground, count: count)
        features = Array(repeating: .none, count: count)
        buildingIDs = Array(repeating: 0, count: count)

        for (i, zone) in map.zones.enumerated() {
            fill(zone.rect) { grid, index in grid.zoneIndex[index] = UInt8(i + 1) }
        }
        for area in map.rock {
            fill(area.rect) { grid, index in grid.terrains[index] = .rock }
        }
        for area in map.impassable {
            fill(area.rect) { grid, index in grid.terrains[index] = .impassable }
        }

        let spotSize = content.buildings.building("drill")?.size ?? TilePoint(x: 1, y: 1)
        for spot in map.spots {
            guard let feature = TileFeature(resource: spot.resource) else { continue }
            fill(TileRect(origin: spot.pos, size: spotSize)) { grid, index in grid.features[index] = feature }
        }
        let anchors = map.anchors
        fill(TileRect(origin: anchors.hab.pos, size: anchors.hab.size)) { grid, index in grid.features[index] = .hab }
        let hatchSize = content.buildings.building("remittance_hatch")?.size ?? TilePoint(x: 1, y: 1)
        for pos in [anchors.hatchA, anchors.hatchB] {
            fill(TileRect(origin: pos, size: hatchSize)) { grid, index in grid.features[index] = .hatch }
        }
        fill(TileRect(origin: anchors.gland.pos, size: anchors.gland.size)) { grid, index in grid.features[index] = .gland }
    }

    private mutating func fill(_ rect: TileRect, _ apply: (inout TileGrid, Int) -> Void) {
        for y in max(0, rect.y)..<min(height, rect.y + rect.height) {
            for x in max(0, rect.x)..<min(width, rect.x + rect.width) {
                apply(&self, y * width + x)
            }
        }
    }

    public func contains(x: Int, y: Int) -> Bool {
        x >= 0 && y >= 0 && x < width && y < height
    }

    public func zone(x: Int, y: Int) -> String {
        zoneIDs[Int(zoneIndex[y * width + x])]
    }

    public func terrain(x: Int, y: Int) -> Terrain {
        terrains[y * width + x]
    }

    public func feature(x: Int, y: Int) -> TileFeature {
        features[y * width + x]
    }

    /// Slice-only terrain edits (the M0.5 station layout). Call before building the VisionField.
    public mutating func setTerrain(_ terrain: Terrain, x: Int, y: Int) {
        guard contains(x: x, y: y) else { return }
        terrains[y * width + x] = terrain
    }

    /// Dynamic factory occupancy. Zero is reserved internally for an empty tile.
    public func buildingID(x: Int, y: Int) -> Int? {
        guard contains(x: x, y: y) else { return nil }
        let id = buildingIDs[y * width + x]
        return id == 0 ? nil : id
    }

    mutating func occupy(_ rect: TileRect, with id: Int) {
        fill(rect) { grid, index in grid.buildingIDs[index] = id }
    }

    /// Off-map, rock and impassable tiles block walking. Buildings are not obstacles yet.
    public func isWalkable(x: Int, y: Int) -> Bool {
        contains(x: x, y: y) && terrain(x: x, y: y) == .ground
    }
}
