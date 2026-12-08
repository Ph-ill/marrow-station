import Foundation

extension FactorySimulation {
    mutating func shipMachineOutputs() {
        for id in orderedIDs {
            guard var building = buildings[id], !building.isTransport, building.isEnabled,
                  let item = building.outputs.keys.sorted().first(where: { building.outputs[$0, default: 0] > 0 }) else { continue }
            let targets = building.outputDirections.flatMap { connections(from: building, direction: $0) }
            if let target = targets.first(where: { canReceive(item, into: $0) }) {
                receive(item, into: target)
                decrement(item, in: &building.outputs)
                buildings[id] = building
            }
        }
    }

    mutating func craft() {
        for id in orderedIDs {
            guard var building = buildings[id], !building.isTransport else { continue }
            let definition = definitions[building.definitionID]!
            if !building.isEnabled {
                building.status = .idle
            } else if let resource = building.resource {
                let multiplier = building.isPowered ? Self.precision : Int64(((definition.unpowered?.speedMult ?? 0) * Double(Self.precision)).rounded())
                if multiplier == 0 {
                    building.status = .idle
                } else if !building.outputs.isEmpty {
                    building.status = .blocked
                } else {
                    let rate = Int64((definition.rate! * Double(Self.precision)).rounded())
                    let threshold = Int64(Simulation.ticksPerSecond) * Self.precision * Self.precision
                    building.progress += rate * multiplier
                    if building.progress >= threshold {
                        building.outputs[resource] = 1
                        building.progress -= threshold
                        building.completedCycles += 1
                    }
                    building.status = .working
                }
            } else if let recipeID = building.recipeID {
                if building.isPowered { craftRecipe(recipes[recipeID]!, in: &building) }
                else { building.status = .idle }
            }
            buildings[id] = building
        }
    }

    private func craftRecipe(_ recipe: BuildingsFile.Recipe, in building: inout FactoryBuilding) {
        let duration = Int64((recipe.seconds * Double(Self.precision)).rounded())
        func outputFits() -> Bool {
            recipe.outputs.allSatisfy { building.outputs[$0.key, default: 0] == 0 }
        }
        func complete() {
            for (item, amount) in recipe.outputs { building.outputs[item, default: 0] += amount }
            building.progress -= duration
            building.crafting = false
            building.completedCycles += 1
        }
        // A finished batch waits intact when the one-batch output buffer is full.
        if building.crafting && building.progress >= duration {
            guard outputFits() else { building.status = .blocked; return }
            complete()
        }
        if !building.crafting {
            guard recipe.inputs.allSatisfy({ building.inputs[$0.key, default: 0] >= $0.value }) else {
                building.progress = 0 // starvation cannot bank time for future ingredients
                building.status = .starved
                return
            }
            for (item, amount) in recipe.inputs {
                let remaining = building.inputs[item, default: 0] - amount
                building.inputs[item] = remaining == 0 ? nil : remaining
            }
            building.crafting = true
        }
        building.progress += Self.tickMicroseconds
        building.status = .working
        if building.progress >= duration {
            if outputFits() { complete() }
            else {
                building.progress = duration // blockage cannot accumulate a burst of work
                building.status = .blocked
            }
        }
    }
}
