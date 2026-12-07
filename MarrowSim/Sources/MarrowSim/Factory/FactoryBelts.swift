import Foundation

extension FactorySimulation {
    private struct MovingItem {
        let building: Int
        let item: String
        let oldPosition: Int64
        let advance: Int64
    }

    private struct Route {
        let target: Int
        let output: Int
    }

    /// Plan every original item's movement, propagate downstream limits, then commit all transfers.
    /// An item can cross at most one tile per tick; it never moves again on arrival. A closed belt
    /// loop can move simultaneously, and back-pressure is independent of the order tiles were placed.
    mutating func moveBelts() {
        var moving: [MovingItem] = []
        var fronts: [Int: Int] = [:]
        var tails: [Int: Int] = [:]
        let transportIDs = orderedIDs.filter { buildings[$0]!.isTransport }
        for id in transportIDs {
            let building = buildings[id]!
            for item in building.beltItems {
                if fronts[id] == nil { fronts[id] = moving.count }
                tails[id] = moving.count
                moving.append(MovingItem(building: id, item: item.item, oldPosition: item.position,
                                         advance: building.isEnabled ? beltAdvancePerTick : 0))
            }
        }
        guard !moving.isEmpty else { return }
        var routes: [Int: Route] = [:]
        let desired = moving.map { $0.oldPosition + $0.advance }

        func route(from id: Int, output: Int, positions: [Int64]) -> Route? {
            let building = buildings[id]!
            let front = fronts[id]!
            let direction = building.outputDirections[output]
            for target in connections(from: building, direction: direction) {
                if buildings[target]!.isTransport {
                    if let tail = tails[target], positions[tail] < itemSpacing + max(0, desired[front] - unitsPerTile) { continue }
                    return Route(target: target, output: output)
                } else if canReceive(moving[front].item, into: target) {
                    return Route(target: target, output: output)
                }
            }
            return nil
        }

        for id in transportIDs where fronts[id] != nil && buildings[id]!.isEnabled {
            let building = buildings[id]!
            // Keep the fixed connection for belts even before there is space to cross; it supplies
            // the cross-tile spacing constraint. Splitters can choose either outgoing lane.
            if building.kind == "conveyor" {
                if let target = connections(from: building, direction: building.outputDirections[0]).first,
                   buildings[target]!.isTransport || canReceive(moving[fronts[id]!].item, into: target) {
                    routes[id] = Route(target: target, output: 0)
                }
            } else {
                for offset in 0..<building.outputDirections.count {
                    let output = (building.nextOutput + offset) % building.outputDirections.count
                    if let selected = route(from: id, output: output, positions: desired) { routes[id] = selected; break }
                }
            }
        }

        func solve() -> (positions: [Int64], stopped: Set<Int>) {
            var stopped = Set<Int>()
            var positions = desired
            var caps = Array(repeating: Int64.max, count: moving.count)
            for (id, front) in fronts where routes[id] == nil { caps[front] = unitsPerTile }

            func relax() {
                // Every constraint is a following distance. Starting at desired positions and only
                // lowering them gives the greatest legal simultaneous movement, including cycles.
                for _ in 0...moving.count {
                    var changed = false
                    for index in moving.indices {
                        let node = moving[index]
                        var limit = caps[index]
                        if fronts[node.building] != index {
                            limit = min(limit, unitsPerTile, positions[index - 1] - itemSpacing)
                        } else if let target = routes[node.building]?.target, let tail = tails[target] {
                            limit = min(limit, unitsPerTile + positions[tail] - itemSpacing)
                        }
                        let position = max(node.oldPosition, min(positions[index], limit))
                        if position != positions[index] { positions[index] = position; changed = true }
                    }
                    if !changed { break }
                }
            }
            relax()
            // Merges arbitrate in map order. Reserve destination space before any mutation so two
            // arms cannot duplicate an item or overfill a recipe's input buffer.
            for _ in 0...moving.count {
                var incomingBelts = Set<Int>()
                var incomingItems: [Int: [String: Int]] = [:]
                var changed = false
                for id in transportIDs {
                    guard let front = fronts[id], positions[front] >= unitsPerTile,
                          !stopped.contains(id), let selected = routes[id] else { continue }
                    let target = buildings[selected.target]!
                    var accepted: Bool
                    if target.isTransport {
                        let entryPosition = max(0, positions[front] - unitsPerTile)
                        let space = tails[target.id].map { positions[$0] - entryPosition >= itemSpacing } ?? true
                        accepted = space && incomingBelts.insert(target.id).inserted
                    } else {
                        let item = moving[front].item
                        let capacity = recipes[target.recipeID!]!.inputs[item, default: 0]
                        let reserved = incomingItems[target.id]?[item] ?? 0
                        accepted = target.inputs[item, default: 0] + reserved < capacity
                        if accepted { incomingItems[target.id, default: [:]][item, default: 0] += 1 }
                    }
                    if !accepted {
                        caps[front] = unitsPerTile
                        stopped.insert(id)
                        changed = true
                    }
                }
                relax()
                // A blocked merge can stop upstream movement; propagate its spacing limits too.
                if !changed { break }
            }
            return (positions, stopped)
        }

        var (positions, stopped) = solve()
        // A preferred lane can become blocked only after its downstream limits propagate.
        // Give such a splitter its other lane in this same tick.
        var rerouted = false
        for id in transportIDs where buildings[id]!.kind == "splitter" && buildings[id]!.isEnabled {
            guard let front = fronts[id], desired[front] >= unitsPerTile, (positions[front] < unitsPerTile || stopped.contains(id)) else { continue }
            let building = buildings[id]!
            for offset in 0..<building.outputDirections.count {
                let output = (building.nextOutput + offset) % building.outputDirections.count
                if output == routes[id]?.output { continue }
                if let alternate = route(from: id, output: output, positions: positions) {
                    routes[id] = alternate
                    rerouted = true
                    break
                }
            }
        }
        if rerouted { (positions, stopped) = solve() }

        var nextItems: [Int: [BeltItem]] = [:]
        for index in moving.indices {
            let node = moving[index]
            if fronts[node.building] == index, positions[index] >= unitsPerTile,
               !stopped.contains(node.building), let selected = routes[node.building] {
                if buildings[selected.target]!.isTransport {
                    nextItems[selected.target, default: []].append(BeltItem(item: node.item, position: positions[index] - unitsPerTile))
                } else { receive(node.item, into: selected.target) }
                if buildings[node.building]!.kind == "splitter" {
                    buildings[node.building]!.nextOutput = (selected.output + 1) % buildings[node.building]!.outputDirections.count
                }
            } else {
                nextItems[node.building, default: []].append(BeltItem(item: node.item, position: positions[index]))
            }
        }
        for id in transportIDs {
            buildings[id]!.beltItems = (nextItems[id] ?? []).sorted { $0.position > $1.position }
            if !buildings[id]!.isEnabled { buildings[id]!.status = .idle }
            else if let front = fronts[id] {
                let transferred = positions[front] >= unitsPerTile && routes[id] != nil && !stopped.contains(id)
                buildings[id]!.status = transferred || positions[front] > moving[front].oldPosition ? .working : .blocked
            } else { buildings[id]!.status = .idle }
        }
    }
}
