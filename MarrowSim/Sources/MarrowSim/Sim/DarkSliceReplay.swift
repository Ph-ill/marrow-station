import Foundation

/// A log of consecutive fixed ticks with identical input.
public struct DarkSliceReplay: Sendable {
    public struct Run: Sendable {
        public let ticks: Int
        public let input: DarkSlice.Input

        public init(_ ticks: Int, _ input: DarkSlice.Input = .init()) {
            precondition(ticks >= 0)
            self.ticks = ticks
            self.input = input
        }
    }

    public var runs: [Run]

    public init(_ runs: [Run]) { self.runs = runs }

    /// Tick zero is the initial state. Stop at the first terminal outcome, omitting unreached ticks.
    public func replay(content: Content, shortCycle: Bool = true, checkpoints: Set<UInt64> = [])
        -> (finalHash: UInt64, hashes: [UInt64: UInt64]) {
        var sim = DarkSlice(content: content, shortCycle: shortCycle)
        var hashes: [UInt64: UInt64] = [:]
        if checkpoints.contains(0) { hashes[0] = sim.stateHash }
        log: for run in runs {
            for _ in 0..<run.ticks {
                sim.step(run.input)
                if checkpoints.contains(sim.tick) { hashes[sim.tick] = sim.stateHash }
                if sim.outcome != .playing { break log }
            }
        }
        return (sim.stateHash, hashes)
    }
}
