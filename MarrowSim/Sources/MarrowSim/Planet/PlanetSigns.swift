import Foundation

/// Everything the app may know about the planet's mood: signs, never numbers (§2 pillar 5, §8.4).
/// Audio, haptics and the teletype render these; nothing outside MarrowSim sees Attention or its Tier.
public struct PlanetSigns: Equatable, Sendable {
    /// The heartbeat bed. A qualitative level for audio to pick a loop from, not a readout.
    public enum Heartbeat: Int, Comparable, Sendable {
        case slow, uneasy, quick, pounding

        public static func < (lhs: Heartbeat, rhs: Heartbeat) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public let heartbeat: Heartbeat
    /// The intrusion line the planet would print right now (`text.json` `intrusion`), if one has been drawn yet.
    public let intrusion: String?

    init(tier: Tier, intrusion: String?) {
        switch tier {
        case .dormant: heartbeat = .slow
        case .stirring: heartbeat = .uneasy
        case .restless: heartbeat = .quick
        case .roused: heartbeat = .pounding
        }
        self.intrusion = intrusion
    }
}
