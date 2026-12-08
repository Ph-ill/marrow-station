import XCTest
@testable import MarrowSim

final class FactoryTests: XCTestCase {
    private func advance(_ sim: inout FactorySimulation, _ ticks: Int) {
        for _ in 0..<ticks { sim.step() }
    }

    private func assertSpacing(_ sim: FactorySimulation, file: StaticString = #filePath, line: UInt = #line) {
        for building in sim.buildings.values where building.isTransport {
            XCTAssertLessThanOrEqual(building.beltItems.count, sim.density + 1)
            let positions = building.beltItems.map(\.position)
            XCTAssertTrue(positions.allSatisfy { $0 >= 0 && $0 <= sim.unitsPerTile }, file: file, line: line)
            for pair in zip(positions, positions.dropFirst()) {
                XCTAssertGreaterThanOrEqual(pair.0 - pair.1, sim.itemSpacing, file: file, line: line)
            }
            for direction in building.outputDirections where building.kind == "conveyor" {
                for target in sim.connections(from: building, direction: direction) where sim.buildings[target]!.isTransport {
                    if let front = building.beltItems.first, let tail = sim.buildings[target]!.beltItems.last {
                        XCTAssertGreaterThanOrEqual(sim.unitsPerTile + tail.position - front.position,
                                                    sim.itemSpacing, file: file, line: line)
                    }
                }
            }
        }
    }

    func testAllRotationsDefineFacesAndOpposites() throws {
        let content = try Repo.content()
        for rotation in BuildingRotation.allCases {
            var sim = FactorySimulation(content: content)
            let id = try sim.place("smelter", at: TilePoint(x: 30, y: 30), rotation: rotation)
            let building = try XCTUnwrap(sim.buildings[id])
            for direction in FactoryDirection.allCases {
                XCTAssertEqual(direction.opposite.opposite, direction)
                XCTAssertEqual(building.face(direction.rotated(by: rotation)).rawValue,
                               content.factory.faces["smelter"]![direction.rawValue])
            }
            XCTAssertTrue(sim.insert("ferrite_ore", into: id, from: .west.rotated(by: rotation)))
            XCTAssertFalse(sim.insert("plate", into: id, from: .west.rotated(by: rotation)))
            XCTAssertFalse(sim.insert("ferrite_ore", into: id, from: .east.rotated(by: rotation)))
        }
    }

    func testRotatedMachineTransfersThroughSecondEdgeCell() throws {
        for rotation in BuildingRotation.allCases {
            var sim = FactorySimulation(content: try Repo.content())
            let machine = try sim.place("smelter", at: TilePoint(x: 30, y: 30), rotation: rotation)
            let direction = FactoryDirection.east.rotated(by: rotation)
            let edge = try XCTUnwrap(sim.buildings[machine]?.edgeTiles(direction).last)
            let delta = direction.offset
            let belt = try sim.place("belt", at: TilePoint(x: edge.x + delta.x, y: edge.y + delta.y), rotation: rotation)
            XCTAssertTrue(sim.insert("ferrite_ore", into: machine, from: .west.rotated(by: rotation)))
            advance(&sim, 41)
            XCTAssertEqual(sim.buildings[belt]?.beltItems.map(\.item), ["plate"])
        }
    }

    func testOutputCannotConnectToOutputOrInactiveFace() throws {
        var sim = FactorySimulation(content: try Repo.content())
        let source = try sim.place("belt", at: TilePoint(x: 30, y: 30))
        let target = try sim.place("belt", at: TilePoint(x: 31, y: 30), rotation: .west)
        XCTAssertTrue(sim.insert("plate", into: source, from: .west))
        advance(&sim, 30)
        XCTAssertTrue(sim.buildings[target]!.beltItems.isEmpty)
        XCTAssertEqual(sim.buildings[source]!.status, .blocked)
        XCTAssertFalse(sim.insert("plate", into: source, from: .east))
        XCTAssertFalse(sim.insert("unknown", into: target, from: .north))
    }

    func testPlacementOccupiesFullFootprintAndRejectsInvalidSitesAtomically() throws {
        let content = try Repo.content()
        var sim = FactorySimulation(content: content)
        let machine = try sim.place("smelter", at: TilePoint(x: 30, y: 30))
        for y in 30...31 { for x in 30...31 { XCTAssertEqual(sim.grid.buildingID(x: x, y: y), machine) } }
        for point in [TilePoint(x: 31, y: 31), TilePoint(x: -1, y: 30), TilePoint(x: 95, y: 95),
                      TilePoint(x: 12, y: 4), content.map.anchors.hab.door, content.map.anchors.hab.pos] {
            XCTAssertThrowsError(try sim.place("smelter", at: point))
        }
        XCTAssertThrowsError(try sim.place("drill", at: TilePoint(x: 32, y: 30)))
        XCTAssertThrowsError(try sim.place("assembler", at: TilePoint(x: 32, y: 30)))
        XCTAssertThrowsError(try sim.place("smelter", at: TilePoint(x: 32, y: 30), recipe: "wire"))
        XCTAssertThrowsError(try sim.place("unknown", at: TilePoint(x: 32, y: 30)))
        XCTAssertThrowsError(try sim.place("lamp", at: TilePoint(x: 32, y: 30)))
        XCTAssertEqual(sim.buildings.count, 1)
        XCTAssertNil(sim.grid.buildingID(x: 32, y: 30))
    }

    func testBeltMovementSpacingBackPressureAndRecovery() throws {
        var sim = FactorySimulation(content: try Repo.content())
        let ids = try (30...33).map { try sim.place("belt", at: TilePoint(x: $0, y: 30)) }
        XCTAssertTrue(sim.insert("plate", into: ids[0], from: .west))
        sim.step()
        XCTAssertEqual(sim.buildings[ids[0]]!.beltItems.first?.position, sim.beltAdvancePerTick)
        XCTAssertFalse(sim.insert("plate", into: ids[0], from: .west))
        var inserted = 1
        for _ in 0..<200 {
            if sim.insert("plate", into: ids[0], from: .west) { inserted += 1 }
            sim.step()
            assertSpacing(sim)
        }
        XCTAssertEqual(inserted, 9)
        XCTAssertEqual(sim.buildings.values.reduce(0) { $0 + $1.beltItems.count }, inserted)
        XCTAssertEqual(sim.buildings[ids[0]]!.status, .blocked)
        var collected = 0
        for _ in 0..<200 {
            if sim.takeOutput(from: ids.last!) != nil { collected += 1 }
            sim.step()
            assertSpacing(sim)
        }
        XCTAssertEqual(collected, inserted)
        XCTAssertTrue(sim.buildings.values.allSatisfy { $0.beltItems.isEmpty })
    }

    func testBeltSaturatedThroughputMatchesContent() throws {
        let content = try Repo.content()
        var sim = FactorySimulation(content: content)
        let a = try sim.place("belt", at: TilePoint(x: 30, y: 30))
        let b = try sim.place("belt", at: TilePoint(x: 31, y: 30))
        var measured = 0
        for tick in 0..<2400 {
            _ = sim.insert("plate", into: a, from: .west)
            sim.step()
            let output = sim.takeOutput(from: b)
            if tick >= 400 && output != nil { measured += 1 }
            assertSpacing(sim)
        }
        let definition = try XCTUnwrap(content.buildings.building("belt"))
        XCTAssertEqual(Double(measured) / 100, definition.speedTilesPerSec! * Double(definition.itemsPerTile!), accuracy: 0.01)
    }

    func testClosedLoopMovesWithoutPlacementOrderBias() throws {
        let sites: [(TilePoint, BuildingRotation)] = [
            (TilePoint(x: 30, y: 30), .east), (TilePoint(x: 31, y: 30), .south),
            (TilePoint(x: 31, y: 31), .west), (TilePoint(x: 30, y: 31), .north)
        ]
        let content = try Repo.content()
        var a = FactorySimulation(content: content), b = FactorySimulation(content: content)
        for (point, rotation) in sites { try a.place("belt", at: point, rotation: rotation) }
        for (point, rotation) in sites.reversed() { try b.place("belt", at: point, rotation: rotation) }
        // A completely packed loop requires simultaneous movement to avoid a false deadlock.
        for id in a.buildings.keys { a.buildings[id]!.beltItems = [BeltItem(item: "plate", position: a.itemSpacing), BeltItem(item: "plate", position: 0)] }
        for id in b.buildings.keys { b.buildings[id]!.beltItems = [BeltItem(item: "plate", position: b.itemSpacing), BeltItem(item: "plate", position: 0)] }
        for _ in 0..<100 {
            a.step(); b.step()
            assertSpacing(a); assertSpacing(b)
            for (point, _) in sites {
                let aid = a.grid.buildingID(x: point.x, y: point.y)!, bid = b.grid.buildingID(x: point.x, y: point.y)!
                XCTAssertEqual(a.buildings[aid]!.beltItems, b.buildings[bid]!.beltItems)
                XCTAssertEqual(a.buildings[aid]!.status, .working)
            }
        }
    }

    func testSplitterBalancesAndUsesUnblockedLaneInEveryRotation() throws {
        for rotation in BuildingRotation.allCases {
            var sim = FactorySimulation(content: try Repo.content())
            let splitter = try sim.place("splitter", at: TilePoint(x: 30, y: 30), rotation: rotation)
            let directions = sim.buildings[splitter]!.outputDirections
            let outputs = try directions.map { direction -> Int in
                let delta = direction.offset
                let turns = BuildingRotation(rawValue: FactoryDirection.allCases.firstIndex(of: direction.rotated(by: .north))!)!
                return try sim.place("belt", at: TilePoint(x: 30 + delta.x, y: 30 + delta.y), rotation: turns)
            }
            var counts = [0, 0]
            for tick in 0..<2000 {
                _ = sim.insert("plate", into: splitter, from: .west.rotated(by: rotation))
                sim.step()
                for index in 0..<2 {
                    if sim.takeOutput(from: outputs[index]) != nil && tick >= 400 { counts[index] += 1 }
                }
                assertSpacing(sim)
            }
            XCTAssertLessThanOrEqual(abs(counts[0] - counts[1]), 1)
            XCTAssertEqual(counts.reduce(0, +), 320, accuracy: 1)
            try sim.setEnabled(outputs[0], false)
            var delivered = 0
            for tick in 0..<1000 {
                _ = sim.insert("plate", into: splitter, from: .west.rotated(by: rotation))
                sim.step()
                if sim.takeOutput(from: outputs[1]) != nil && tick >= 200 { delivered += 1 }
                assertSpacing(sim)
            }
            XCTAssertEqual(delivered, 160, accuracy: 1)
        }
    }

    func testEveryRecipeConsumesAndProducesExactDataQuantities() throws {
        let content = try Repo.content()
        for recipe in content.buildings.recipes {
            let definition = try XCTUnwrap(content.buildings.buildings.first { ($0.recipes ?? []).contains(recipe.id) })
            var sim = FactorySimulation(content: content)
            let id = try sim.place(definition.id, at: TilePoint(x: 30, y: 30), recipe: recipe.id)
            // Ten cycles with continuous input and immediate output collection checks ratios and rates.
            var consumed: [String: Int] = [:], produced: [String: Int] = [:]
            let ticks = Int(recipe.seconds * Double(Simulation.ticksPerSecond)) * 10
            for _ in 0..<ticks {
                for item in recipe.inputs.keys.sorted() {
                    while sim.insert(item, into: id, from: .west) { consumed[item, default: 0] += 1 }
                }
                sim.step()
                while let item = sim.takeOutput(from: id) { produced[item, default: 0] += 1 }
            }
            XCTAssertEqual(sim.buildings[id]!.completedCycles, 10, recipe.id)
            XCTAssertEqual(produced, recipe.outputs.mapValues { $0 * 10 }, recipe.id)
            for (item, count) in recipe.inputs {
                XCTAssertEqual(consumed[item, default: 0] - sim.buildings[id]!.inputs[item, default: 0], count * 10, recipe.id)
                XCTAssertEqual(recipe.inputPerSecond(item), Double(count) / recipe.seconds)
            }
        }
    }

    func testStarvationPowerPauseAndOutputBlockageDoNotBankWork() throws {
        var sim = FactorySimulation(content: try Repo.content())
        let id = try sim.place("smelter", at: TilePoint(x: 30, y: 30))
        advance(&sim, 200)
        XCTAssertEqual(sim.buildings[id]!.status, .starved)
        XCTAssertTrue(sim.insert("ferrite_ore", into: id, from: .west))
        advance(&sim, 20)
        try sim.setPowered(id, false)
        advance(&sim, 200)
        XCTAssertNil(sim.takeOutput(from: id))
        try sim.setPowered(id, true)
        advance(&sim, 19)
        XCTAssertNil(sim.takeOutput(from: id))
        sim.step()
        XCTAssertEqual(sim.takeOutput(from: id), "plate")
        for _ in 0..<200 {
            _ = sim.insert("ferrite_ore", into: id, from: .west)
            sim.step()
        }
        XCTAssertEqual(sim.buildings[id]!.status, .blocked)
        XCTAssertEqual(sim.takeOutput(from: id), "plate")
        sim.step() // releases the waiting completed batch, starts the buffered batch
        XCTAssertEqual(sim.takeOutput(from: id), "plate")
        advance(&sim, 38)
        XCTAssertNil(sim.takeOutput(from: id))
        sim.step()
        XCTAssertEqual(sim.takeOutput(from: id), "plate")
    }

    func testDrillResourcesAndUnpoweredRateComeFromContent() throws {
        let content = try Repo.content()
        let drill = try XCTUnwrap(content.buildings.building("drill"))
        for resource in drill.validOn! {
            let spot = try XCTUnwrap(content.map.spots.first { $0.resource == resource })
            for powered in [true, false] {
                var sim = FactorySimulation(content: content)
                let id = try sim.place("drill", at: spot.pos)
                try sim.setPowered(id, powered)
                var count = 0
                for _ in 0..<3200 {
                    sim.step()
                    if let item = sim.takeOutput(from: id) { XCTAssertEqual(item, resource); count += 1 }
                }
                let expected = 160 * drill.rate! * (powered ? 1 : drill.unpowered!.speedMult)
                XCTAssertEqual(Double(count), expected, accuracy: 1)
            }
        }
    }

    func testDrillSmelterOutputSteadyStateRateAndBackPressure() throws {
        let content = try Repo.content()
        var sim = FactorySimulation(content: content)
        let drill = try sim.place("drill", at: TilePoint(x: 36, y: 58))
        try sim.place("belt", at: TilePoint(x: 38, y: 58))
        let smelter = try sim.place("smelter", at: TilePoint(x: 39, y: 58))
        let output = try sim.place("belt", at: TilePoint(x: 41, y: 58))
        let recipe = try XCTUnwrap(content.buildings.recipe("ferrite_plate"))
        var delivered = 0
        for tick in 0..<4400 {
            sim.step()
            if let item = sim.takeOutput(from: output) {
                XCTAssertEqual(item, "plate")
                if tick >= 400 { delivered += 1 }
            }
            assertSpacing(sim)
        }
        XCTAssertEqual(Double(delivered) / 200, recipe.outputPerSecond("plate"), accuracy: 0.005)
        advance(&sim, 400)
        XCTAssertEqual(sim.buildings[drill]!.status, .blocked)
        XCTAssertEqual(sim.buildings[smelter]!.status, .blocked)
        let cycles = sim.buildings[drill]!.completedCycles
        advance(&sim, 200)
        XCTAssertEqual(sim.buildings[drill]!.completedCycles, cycles)
    }

    func testChangedContentControlsTransportCraftingAndFootprint() throws {
        var files = try Repo.contentFiles()
        files = try editing(files, "buildings.json") { json in
            setJSONValue(1, at: ["buildings", 0, "speedTilesPerSec"], in: &json)
            setJSONValue(4, at: ["buildings", 0, "itemsPerTile"], in: &json)
            setJSONValue([3, 2], at: ["buildings", 4, "size"], in: &json)
            setJSONValue(0.075, at: ["recipes", 0, "sec"], in: &json)
        }
        let content = try Content.load(files: files)
        var sim = FactorySimulation(content: content)
        let a = try sim.place("belt", at: TilePoint(x: 30, y: 30))
        let b = try sim.place("belt", at: TilePoint(x: 31, y: 30))
        var delivered = 0
        for tick in 0..<2400 {
            _ = sim.insert("plate", into: a, from: .west)
            sim.step()
            if sim.takeOutput(from: b) != nil && tick >= 400 { delivered += 1 }
            assertSpacing(sim)
        }
        XCTAssertEqual(delivered, 400)
        let machine = try sim.place("smelter", at: TilePoint(x: 34, y: 30), rotation: .south)
        XCTAssertEqual(sim.buildings[machine]!.footprint.width, 2)
        XCTAssertEqual(sim.buildings[machine]!.footprint.height, 3)
        XCTAssertEqual(sim.grid.buildingID(x: 35, y: 32), machine)
        var plates = 0
        for _ in 0..<300 {
            _ = sim.insert("ferrite_ore", into: machine, from: .north)
            sim.step()
            if sim.takeOutput(from: machine) != nil { plates += 1 }
        }
        XCTAssertEqual(plates, 200, "fractional-tick recipes retain their remainder")
    }

    func testMaximumValidatedBeltSpeedMovesOnlyOneFrontPerTick() throws {
        let files = try editing(Repo.contentFiles(), "buildings.json") { json in
            setJSONValue(20, at: ["buildings", 0, "speedTilesPerSec"], in: &json)
            setJSONValue(1, at: ["buildings", 0, "itemsPerTile"], in: &json)
        }
        var sim = FactorySimulation(content: try Content.load(files: files))
        let a = try sim.place("belt", at: TilePoint(x: 30, y: 30))
        let b = try sim.place("belt", at: TilePoint(x: 31, y: 30))
        sim.buildings[a]!.beltItems = [BeltItem(item: "plate", position: sim.unitsPerTile), BeltItem(item: "plate", position: 0)]
        sim.step()
        XCTAssertEqual(sim.buildings[a]!.beltItems.count, 1)
        XCTAssertEqual(sim.buildings[b]!.beltItems.count, 1)
        assertSpacing(sim)
    }

    func testMergingBeltsConserveItemsAndReserveMachineInputs() throws {
        var sim = FactorySimulation(content: try Repo.content())
        let a = try sim.place("belt", at: TilePoint(x: 30, y: 30))
        let b = try sim.place("belt", at: TilePoint(x: 31, y: 29), rotation: .south)
        let output = try sim.place("belt", at: TilePoint(x: 31, y: 30))
        var inserted = 0, delivered = 0
        for _ in 0..<1000 {
            for id in [a, b] { if sim.insert("plate", into: id, from: .west) { inserted += 1 } }
            sim.step()
            if sim.takeOutput(from: output) != nil { delivered += 1 }
            for building in sim.buildings.values {
                for (front, back) in zip(building.beltItems, building.beltItems.dropFirst()) {
                    XCTAssertGreaterThanOrEqual(front.position - back.position, sim.itemSpacing)
                }
            }
        }
        XCTAssertEqual(inserted, delivered + sim.buildings.values.reduce(0) { $0 + $1.beltItems.count })
        XCTAssertGreaterThan(delivered, 150)

        var factory = FactorySimulation(content: try Repo.content())
        let machine = try factory.place("smelter", at: TilePoint(x: 31, y: 30))
        let inputs = try [30, 31].map { try factory.place("belt", at: TilePoint(x: 30, y: $0)) }
        for id in inputs { factory.buildings[id]!.beltItems = [BeltItem(item: "ferrite_ore", position: factory.unitsPerTile)] }
        factory.step()
        XCTAssertEqual(factory.buildings[machine]!.completedCycles, 0)
        XCTAssertEqual(factory.buildings.values.reduce(0) { $0 + $1.beltItems.count }, 1)
        XCTAssertTrue(factory.buildings[machine]!.crafting)
    }

    func testFactoryCommandsReplayAndErrorsArePerTick() throws {
        let content = try Repo.content()
        var a = Simulation(content: content, seed: 42), b = Simulation(content: content, seed: 42)
        let log: [[Command]] = [
            [.factory(.place("belt", at: TilePoint(x: 30, y: 30)))],
            [.factory(.insert("plate", into: 1, from: .west))],
            [.factory(.place("belt", at: TilePoint(x: 30, y: 30)))],
            [.factory(.setEnabled(1, false))], [.factory(.setEnabled(1, true))], []
        ]
        for commands in log {
            a.step(commands); b.step(commands)
            XCTAssertEqual(a.stateHash, b.stateHash)
            XCTAssertEqual(a.factory.tick, a.tick)
            XCTAssertEqual(a.grid.buildingID(x: 30, y: 30), 1)
        }
        XCTAssertTrue(a.factoryErrors.isEmpty)
        a.step([.factory(.setPowered(999, true)), .factory(.insert("missing", into: 1, from: .west))])
        XCTAssertEqual(a.factoryErrors, [.unknownInstance(999), .rejectedItem("missing")])
        XCTAssertNotEqual(a.stateHash, b.stateHash)
        a.step()
        XCTAssertTrue(a.factoryErrors.isEmpty)
    }
}
