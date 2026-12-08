import Foundation

extension Content {
    /// The integer simulation uses micro-units; reject content it cannot represent faithfully.
    private func representable(_ value: Double, maximum: Double) -> Bool {
        value.isFinite && value > 0 && value <= maximum
            && abs(value * 1_000_000 - (value * 1_000_000).rounded()) < 0.0001
    }

    func validateFactory(into v: inout ContentValidator) {
        let file = "buildings.json"
        let catalogFile = "FactoryContent.json"
        v.checkUnique(buildings.buildings.map(\.id), file, "buildings")
        v.checkUnique(buildings.recipes.map(\.id), file, "recipes")
        v.checkUnique(factory.items, catalogFile, "items")
        let items = Set(factory.items)
        v.check(!items.isEmpty && !items.contains(""), catalogFile, "items", "item IDs must be nonempty")
        // 'quota' and 'mixed' are route labels, not physical items.
        for item in Set(schema.values("resource") + schema.values("cargo")).subtracting(["quota", "mixed"]).sorted() {
            v.check(items.contains(item), catalogFile, "items", "schema item '\(item)' is missing")
        }
        let directions = Set(["north", "east", "south", "west"])
        let buildingIDs = Set(buildings.buildings.map(\.id))
        let recipeIDs = Set(buildings.recipes.map(\.id))
        for id in factory.faces.keys.sorted() {
            v.check(buildingIDs.contains(id), catalogFile, "faces.\(id)", "unknown building")
        }
        for (index, b) in buildings.buildings.enumerated() {
            let path = "buildings[\(index)]"
            v.check(!b.id.isEmpty, file, "\(path).id", "ID must be nonempty")
            v.checkEnum(b.kind, schema.values("kind"), enumName: "kind", file, "\(path).kind")
            v.check(b.size.x > 0 && b.size.y > 0, file, "\(path).size", "footprint must be positive")
            let facePath = "faces.\(b.id)"
            let faces = factory.faces[b.id] ?? [:]
            v.check(Set(faces.keys) == directions, catalogFile, facePath, "define north, east, south and west")
            for direction in directions.sorted() {
                v.check(["input", "output", "none"].contains(faces[direction] ?? ""), catalogFile,
                        "\(facePath).\(direction)", "face must be input, output or none")
            }
            let inputs = faces.values.filter { $0 == "input" }.count
            let outputs = faces.values.filter { $0 == "output" }.count
            switch b.kind {
            case "conveyor":
                v.check(inputs == 3 && outputs == 1, catalogFile, facePath, "a belt needs three inputs and one output")
                v.check(b.size == TilePoint(x: 1, y: 1), file, "\(path).size", "a belt occupies one tile")
                v.check(representable(b.speedTilesPerSec ?? 0, maximum: Double(Simulation.ticksPerSecond)), file,
                        "\(path).speedTilesPerSec", "speed must be positive, representable in micro-tiles/s and at most one tile per tick")
                v.check((1...1_000).contains(b.itemsPerTile ?? 0), file, "\(path).itemsPerTile", "density must be in 1...1000")
                v.check((b.speedTilesPerSec ?? 0) * Double(b.itemsPerTile ?? 0) <= Double(Simulation.ticksPerSecond),
                        file, "\(path).speedTilesPerSec", "throughput must not exceed one item per tick")
            case "splitter":
                v.check(inputs == 1 && outputs == 2, catalogFile, facePath, "a splitter needs one input and two outputs")
                v.check(b.size == TilePoint(x: 1, y: 1), file, "\(path).size", "a splitter occupies one tile")
            case "extractor":
                v.check(inputs == 0 && outputs > 0, catalogFile, facePath, "an extractor needs an output and no inputs")
                v.check(representable(b.rate ?? 0, maximum: Double(Simulation.ticksPerSecond)), file,
                        "\(path).rate", "rate must be positive, representable in micro-items/s and at most one item per tick")
                v.check(!(b.validOn ?? []).isEmpty, file, "\(path).validOn", "an extractor needs resources")
                for resource in b.validOn ?? [] {
                    v.check(schema.values("resource").contains(resource) && items.contains(resource), file,
                            "\(path).validOn", "unknown resource '\(resource)'")
                }
                if let mult = b.unpowered?.speedMult {
                    v.check(mult == 0 || representable(mult, maximum: 1), file,
                            "\(path).unpowered.speedMult", "must be in [0, 1] and representable in millionths")
                }
            case "crafter":
                v.check(inputs > 0 && outputs > 0, catalogFile, facePath, "a crafter needs input and output faces")
                v.check(!(b.recipes ?? []).isEmpty, file, "\(path).recipes", "a crafter needs recipes")
            default: break
            }
            for recipe in b.recipes ?? [] {
                v.check(recipeIDs.contains(recipe), file, "\(path).recipes", "unknown recipe '\(recipe)'")
            }
        }
        v.check(buildings.buildings.filter { $0.kind == "conveyor" }.count == 1, file, "buildings",
                "factory transport requires exactly one belt definition")
        for (index, recipe) in buildings.recipes.enumerated() {
            let path = "recipes[\(index)]"
            v.check(!recipe.id.isEmpty, file, "\(path).id", "ID must be nonempty")
            v.check(buildings.buildings.contains { $0.kind == "crafter" && ($0.recipes ?? []).contains(recipe.id) },
                    file, "\(path).id", "recipe must be assigned to a crafter")
            v.check(representable(recipe.seconds, maximum: 1_000_000)
                        && recipe.seconds >= 1.0 / Double(Simulation.ticksPerSecond),
                    file, "\(path).sec", "duration must be representable in microseconds and at least one tick")
            for (label, amounts) in [("in", recipe.inputs), ("out", recipe.outputs)] {
                v.check(!amounts.isEmpty, file, "\(path).\(label)", "recipe needs at least one item")
                for (item, count) in amounts.sorted(by: { $0.key < $1.key }) {
                    v.check(items.contains(item), file, "\(path).\(label).\(item)", "unknown item")
                    v.check((1...10_000).contains(count), file, "\(path).\(label).\(item)", "quantity must be in 1...10000")
                }
            }
        }
    }
}
