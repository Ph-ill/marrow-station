import Foundation

/// Day → Dusk → Night → Dawn, repeating, with lengths from `events.json` `cycle.phases`.
/// Works in whole ticks so phase boundaries are exact at the fixed tick rate.
public struct CycleClock: Sendable {
    public struct Position: Equatable, Sendable {
        /// 1-based cycle number (Cycle N = Day N → Dusk N → Night N → Dawn N).
        public let cycle: Int
        public let phase: Phase
        public let secondsIntoPhase: Double
        public let phaseLength: Double
        public let secondsIntoCycle: Double

        /// 0 at the start of the phase, approaching 1 at its end.
        public var phaseProgress: Double { phaseLength > 0 ? secondsIntoPhase / phaseLength : 0 }
    }

    public let phases: [EventsFile.PhaseSpec]
    public let ticksPerSecond: Int
    private let phaseTicks: [Int]
    public let ticksPerCycle: Int

    public init(phases: [EventsFile.PhaseSpec], ticksPerSecond: Int = Simulation.ticksPerSecond) {
        precondition(!phases.isEmpty, "a cycle needs at least one phase")
        precondition(ticksPerSecond > 0)
        self.phases = phases
        self.ticksPerSecond = ticksPerSecond
        phaseTicks = phases.map { max(1, Int(($0.sec * Double(ticksPerSecond)).rounded())) }
        ticksPerCycle = phaseTicks.reduce(0, +)
    }

    public init(content: Content) {
        self.init(phases: content.events.cycle.phases)
    }

    public var cycleLength: Double { Double(ticksPerCycle) / Double(ticksPerSecond) }

    public func length(of phase: Phase) -> Double {
        phases.filter { $0.id == phase }.map(\.sec).reduce(0, +)
    }

    /// Seconds from the start of a cycle to the start of `phase`.
    public func start(of phase: Phase) -> Double? {
        guard let index = phases.firstIndex(where: { $0.id == phase }) else { return nil }
        return Double(phaseTicks[..<index].reduce(0, +)) / Double(ticksPerSecond)
    }

    public func position(atTick tick: UInt64) -> Position {
        let perCycle = UInt64(ticksPerCycle)
        let cycle = Int(tick / perCycle) + 1
        var remaining = Int(tick % perCycle)
        let intoCycle = remaining
        var index = 0
        while remaining >= phaseTicks[index] {
            remaining -= phaseTicks[index]
            index += 1
        }
        let rate = Double(ticksPerSecond)
        return Position(cycle: cycle,
                        phase: phases[index].id,
                        secondsIntoPhase: Double(remaining) / rate,
                        phaseLength: Double(phaseTicks[index]) / rate,
                        secondsIntoCycle: Double(intoCycle) / rate)
    }

    public func position(atSeconds seconds: Double) -> Position {
        position(atTick: UInt64(max(0, (seconds * Double(ticksPerSecond)).rounded(.down))))
    }
}
