import Foundation

extension FactorySimulation {
    /// Stable FNV-1a over placements, inventories, progress, transport and arbitration state.
    /// Swift's randomized Dictionary/Hasher iteration never participates in replay.
    public var stateHash: UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        func mix(_ value: UInt64) {
            var value = value
            for _ in 0..<8 {
                hash ^= value & 0xFF
                hash &*= 0x0000_0100_0000_01B3
                value >>= 8
            }
        }
        func string(_ value: String) {
            mix(UInt64(value.utf8.count))
            for byte in value.utf8 { mix(UInt64(byte)) }
        }
        func inventory(_ values: [String: Int]) {
            mix(UInt64(values.count))
            for key in values.keys.sorted() { string(key); mix(UInt64(values[key]!)) }
        }
        mix(tick)
        mix(UInt64(nextID))
        for id in buildings.keys.sorted() {
            let building = buildings[id]!
            mix(UInt64(id))
            string(building.definitionID)
            mix(UInt64(building.origin.x))
            mix(UInt64(building.origin.y))
            mix(UInt64(building.rotation.rawValue))
            string(building.recipeID ?? "")
            string(building.resource ?? "")
            string(building.status.rawValue)
            mix(building.isEnabled ? 1 : 0)
            mix(building.isPowered ? 1 : 0)
            mix(building.completedCycles)
            mix(UInt64(building.progress))
            mix(building.crafting ? 1 : 0)
            mix(UInt64(building.nextOutput))
            inventory(building.inputs)
            inventory(building.outputs)
            mix(UInt64(building.beltItems.count))
            for item in building.beltItems { string(item.item); mix(UInt64(item.position)) }
        }
        return hash
    }
}
