import Foundation

/// The hidden Tier. Internal on purpose: the app must never branch on it directly (§2 pillar 5).
enum Tier: Int, CaseIterable, Comparable, Sendable {
    case dormant, stirring, restless, roused

    var name: String {
        switch self {
        case .dormant: return "dormant"
        case .stirring: return "stirring"
        case .restless: return "restless"
        case .roused: return "roused"
        }
    }

    static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// How much the planet notices you, 0–100. Never shown as a number; internal to MarrowSim (§8.4, §12.1).
/// M0 has no gain or decay sources yet; those arrive with extraction and the Director.
struct Attention: Sendable {
    static let range = 0.0...100.0

    private(set) var value: Double
    /// Lower bound of each Tier, indexed by `Tier.rawValue` (`events.json` `attention.tiers`).
    let thresholds: [Double]

    init(thresholds byName: [String: Double], value: Double = 0) {
        thresholds = Tier.allCases.map { byName[$0.name] ?? .infinity }
        self.value = min(max(value, Self.range.lowerBound), Self.range.upperBound)
    }

    init(content: Content, value: Double = 0) {
        self.init(thresholds: content.events.attention.tiers, value: value)
    }

    var tier: Tier { tier(for: value) }

    /// Same rule as `model/sim.py` `tier()`: the highest Tier whose threshold `a` reaches.
    func tier(for a: Double) -> Tier {
        Tier.allCases.last { a >= thresholds[$0.rawValue] } ?? .dormant
    }

    mutating func add(_ delta: Double) {
        value = min(max(value + delta, Self.range.lowerBound), Self.range.upperBound)
    }
}
