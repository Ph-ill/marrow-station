import Foundation

/// Map axes: north is decreasing y. The content layouts face east before rotation.
public enum FactoryDirection: String, CaseIterable, Sendable {
    case north, east, south, west

    public var opposite: Self { rotated(by: .west) }

    public func rotated(by rotation: BuildingRotation) -> Self {
        let index = Self.allCases.firstIndex(of: self)!
        return Self.allCases[(index + rotation.rawValue) % 4]
    }

    public var offset: TilePoint {
        switch self {
        case .north: return TilePoint(x: 0, y: -1)
        case .east: return TilePoint(x: 1, y: 0)
        case .south: return TilePoint(x: 0, y: 1)
        case .west: return TilePoint(x: -1, y: 0)
        }
    }
}

/// Clockwise quarter turns from the east-facing content layout, anchored at the footprint's top left.
public enum BuildingRotation: Int, CaseIterable, Sendable {
    case east = 0, south, west, north
}

public enum BuildingFace: String, Sendable { case none, input, output }
public enum FactoryStatus: String, Sendable { case idle, working, starved, blocked }

public enum FactoryError: Error, Equatable, Sendable {
    case unknownBuilding(String)
    case unsupportedBuilding(String)
    case invalidRecipe(String)
    case invalidPlacement(TilePoint)
    case missingResource(TilePoint)
    case unknownInstance(Int)
    case rejectedItem(String)
}

public enum FactoryCommand: Equatable, Sendable {
    case place(String, at: TilePoint, rotation: BuildingRotation = .east, recipe: String? = nil)
    case insert(String, into: Int, from: FactoryDirection)
    case setEnabled(Int, Bool)
    case setPowered(Int, Bool)
}

/// Integer distance from a transport tile's inlet; use FactorySimulation.unitsPerTile for rendering.
public struct BeltItem: Equatable, Sendable {
    public let item: String
    public internal(set) var position: Int64
}

public struct FactoryBuilding: Equatable, Sendable {
    public let id: Int
    public let definitionID: String
    public let origin: TilePoint
    public let rotation: BuildingRotation
    public let footprint: TileRect
    public let faces: [FactoryDirection: BuildingFace]
    public let recipeID: String?
    public let resource: String?
    public internal(set) var inputs: [String: Int] = [:]
    public internal(set) var outputs: [String: Int] = [:]
    /// Front to back, in descending position order.
    public internal(set) var beltItems: [BeltItem] = []
    public internal(set) var status: FactoryStatus = .idle
    public internal(set) var isEnabled = true
    public internal(set) var isPowered = true
    public internal(set) var completedCycles: UInt64 = 0
    var progress: Int64 = 0
    var crafting = false
    var nextOutput = 0
    let kind: String
    let outputDirections: [FactoryDirection]

    public func face(_ direction: FactoryDirection) -> BuildingFace { faces[direction] ?? .none }

    /// All cells on an active edge are ports, including the second cell of a 2×2 machine.
    public func edgeTiles(_ direction: FactoryDirection) -> [TilePoint] {
        switch direction {
        case .north, .south:
            let y = direction == .north ? footprint.y : footprint.y + footprint.height - 1
            return (footprint.x..<(footprint.x + footprint.width)).map { TilePoint(x: $0, y: y) }
        case .east, .west:
            let x = direction == .west ? footprint.x : footprint.x + footprint.width - 1
            return (footprint.y..<(footprint.y + footprint.height)).map { TilePoint(x: x, y: $0) }
        }
    }

    var isTransport: Bool { kind == "conveyor" || kind == "splitter" }
}

extension BuildingsFile.Recipe {
    public func inputPerSecond(_ item: String) -> Double { Double(inputs[item] ?? 0) / seconds }
    public func outputPerSecond(_ item: String) -> Double { Double(outputs[item] ?? 0) / seconds }
}
