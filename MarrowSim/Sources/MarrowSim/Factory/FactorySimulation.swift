import Foundation

/// Lights-on factory on the map's TileGrid. One step is exactly one Simulation tick.
/// Placement is explicit: construction, prebuilt setup, power networks and Hab/Hatch rules belong to later milestones.
public struct FactorySimulation: Sendable {
    static let precision: Int64 = 1_000_000
    static let tickMicroseconds = precision / Int64(Simulation.ticksPerSecond)
    public let unitsPerTile: Int64
    public let itemSpacing: Int64
    public let beltAdvancePerTick: Int64
    public private(set) var grid: TileGrid
    public private(set) var tick: UInt64 = 0
    public internal(set) var buildings: [Int: FactoryBuilding] = [:]
    let content: Content
    let definitions: [String: BuildingsFile.Building]
    let recipes: [String: BuildingsFile.Recipe]
    let items: Set<String>
    let density: Int
    var nextID = 1
    /// Spatial order makes transfer arbitration independent of placement order and dictionary hashing.
    var orderedIDs: [Int] = []

    public init(content: Content) {
        self.content = content
        grid = TileGrid(content: content)
        definitions = Dictionary(uniqueKeysWithValues: content.buildings.buildings.map { ($0.id, $0) })
        recipes = Dictionary(uniqueKeysWithValues: content.buildings.recipes.map { ($0.id, $0) })
        items = Set(content.factory.items)
        let belt = content.buildings.buildings.first { $0.kind == "conveyor" }!
        density = belt.itemsPerTile!
        // Include density in the scale so even 3 items/tile have exact integer spacing.
        itemSpacing = Int64(Simulation.ticksPerSecond) * Self.precision
        unitsPerTile = itemSpacing * Int64(density)
        beltAdvancePerTick = Int64((belt.speedTilesPerSec! * Double(Self.precision)).rounded()) * Int64(density)
    }

    @discardableResult
    public mutating func place(_ definitionID: String, at origin: TilePoint,
                               rotation: BuildingRotation = .east, recipe recipeID: String? = nil) throws -> Int {
        guard let definition = definitions[definitionID] else { throw FactoryError.unknownBuilding(definitionID) }
        guard ["conveyor", "splitter", "extractor", "crafter"].contains(definition.kind) else {
            throw FactoryError.unsupportedBuilding(definitionID)
        }
        let size = rotation.rawValue % 2 == 0 ? definition.size : TilePoint(x: definition.size.y, y: definition.size.x)
        guard origin.x >= 0, origin.y >= 0, origin.x <= grid.width - size.x, origin.y <= grid.height - size.y else {
            throw FactoryError.invalidPlacement(origin)
        }
        let footprint = TileRect(origin: origin, size: size)
        for y in origin.y..<(origin.y + size.y) {
            for x in origin.x..<(origin.x + size.x) {
                let point = TilePoint(x: x, y: y)
                guard grid.terrain(x: x, y: y) == .ground, grid.buildingID(x: x, y: y) == nil,
                      ![TileFeature.hab, .hatch, .gland].contains(grid.feature(x: x, y: y)),
                      point != content.map.anchors.hab.door else { throw FactoryError.invalidPlacement(point) }
            }
        }
        var resource: String?
        if definition.kind == "extractor" {
            guard let spot = content.map.spots.first(where: { $0.pos == origin }),
                  (definition.validOn ?? []).contains(spot.resource) else { throw FactoryError.missingResource(origin) }
            resource = spot.resource
        }
        let selectedRecipe: String?
        if definition.kind == "crafter" {
            selectedRecipe = recipeID ?? (definition.recipes?.count == 1 ? definition.recipes?.first : nil)
            guard let selectedRecipe, (definition.recipes ?? []).contains(selectedRecipe) else {
                throw FactoryError.invalidRecipe(recipeID ?? "")
            }
        } else {
            guard recipeID == nil else { throw FactoryError.invalidRecipe(recipeID!) }
            selectedRecipe = nil
        }
        let layout = content.factory.faces[definitionID]!
        var faces: [FactoryDirection: BuildingFace] = [:]
        for direction in FactoryDirection.allCases {
            faces[direction.rotated(by: rotation)] = BuildingFace(rawValue: layout[direction.rawValue]!)!
        }
        let outputs = FactoryDirection.allCases.filter { layout[$0.rawValue] == "output" }.map { $0.rotated(by: rotation) }
        let id = nextID
        buildings[id] = FactoryBuilding(id: id, definitionID: definitionID, origin: origin, rotation: rotation,
                                       footprint: footprint, faces: faces, recipeID: selectedRecipe, resource: resource,
                                       kind: definition.kind, outputDirections: outputs)
        grid.occupy(footprint, with: id)
        nextID += 1
        orderedIDs.append(id)
        orderedIDs.sort {
            let a = buildings[$0]!.origin, b = buildings[$1]!.origin
            return a.y == b.y ? a.x < b.x : a.y < b.y
        }
        return id
    }

    /// Hand-feeding obeys the same face, item filter and bounded-buffer checks as transport.
    @discardableResult
    public mutating func insert(_ item: String, into id: Int, from direction: FactoryDirection) -> Bool {
        guard let building = buildings[id], building.face(direction) == .input, canReceive(item, into: id) else { return false }
        receive(item, into: id)
        return true
    }

    /// Collect a ready item at the output. Transport items must reach the end of their tile first.
    /// Positions include both endpoints: a blocked terminal can hold one extra item at its exit.
    /// Spacing is enforced across tile boundaries, so internal exits never add line capacity.
    /// This is also the boundary API for a future Hab Port or consumer.
    public mutating func takeOutput(from id: Int) -> String? {
        guard var building = buildings[id] else { return nil }
        let item: String
        if building.isTransport {
            guard let front = building.beltItems.first, front.position == unitsPerTile else { return nil }
            item = building.beltItems.removeFirst().item
        } else {
            guard let key = building.outputs.keys.sorted().first(where: { building.outputs[$0, default: 0] > 0 }) else { return nil }
            item = key
            decrement(item, in: &building.outputs)
        }
        buildings[id] = building
        return item
    }

    public mutating func setEnabled(_ id: Int, _ enabled: Bool) throws {
        guard buildings[id] != nil else { throw FactoryError.unknownInstance(id) }
        buildings[id]!.isEnabled = enabled
    }

    /// External power input for M1; the power network is a separate milestone.
    public mutating func setPowered(_ id: Int, _ powered: Bool) throws {
        guard buildings[id] != nil else { throw FactoryError.unknownInstance(id) }
        buildings[id]!.isPowered = powered
    }

    public mutating func apply(_ command: FactoryCommand) throws {
        switch command {
        case let .place(definition, origin, rotation, recipe): try place(definition, at: origin, rotation: rotation, recipe: recipe)
        case let .insert(item, id, direction):
            guard insert(item, into: id, from: direction) else { throw FactoryError.rejectedItem(item) }
        case let .setEnabled(id, enabled): try setEnabled(id, enabled)
        case let .setPowered(id, powered): try setPowered(id, powered)
        }
    }

    public mutating func step() {
        moveBelts()
        shipMachineOutputs()
        craft()
        tick += 1
    }

    func canReceive(_ item: String, into id: Int) -> Bool {
        guard items.contains(item), let building = buildings[id] else { return false }
        if building.isTransport {
            return (building.beltItems.last?.position ?? itemSpacing) >= itemSpacing
        }
        guard let recipeID = building.recipeID, let amount = recipes[recipeID]!.inputs[item] else { return false }
        return building.inputs[item, default: 0] < amount
    }

    mutating func receive(_ item: String, into id: Int) {
        if buildings[id]!.isTransport { buildings[id]!.beltItems.append(BeltItem(item: item, position: 0)) }
        else { buildings[id]!.inputs[item, default: 0] += 1 }
    }

    func decrement(_ item: String, in inventory: inout [String: Int]) {
        let count = inventory[item, default: 0] - 1
        inventory[item] = count > 0 ? count : nil
    }

    /// Adjacent matching faces only; iterate local face order, then edge cells, deterministically.
    func connections(from building: FactoryBuilding, direction: FactoryDirection) -> [Int] {
        let offset = direction.offset
        return building.edgeTiles(direction).compactMap { tile in
            guard let id = grid.buildingID(x: tile.x + offset.x, y: tile.y + offset.y),
                  buildings[id]!.face(direction.opposite) == .input else { return nil }
            return id
        }
    }
}
