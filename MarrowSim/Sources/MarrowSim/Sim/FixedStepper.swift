import Foundation

/// Turns variable frame times into a whole number of fixed ticks, capped per frame so a long stall
/// (backgrounding, a debugger pause) drops time instead of spiralling.
public struct FixedStepper: Sendable {
    public let tickInterval: Double
    public var maxTicksPerFrame: Int
    public private(set) var accumulator: Double = 0

    public init(ticksPerSecond: Int = Simulation.ticksPerSecond, maxTicksPerFrame: Int = Simulation.maxCatchUpTicks) {
        precondition(ticksPerSecond > 0 && maxTicksPerFrame > 0)
        tickInterval = 1 / Double(ticksPerSecond)
        self.maxTicksPerFrame = maxTicksPerFrame
    }

    /// Adds `frameTime` seconds and returns how many ticks to run now.
    public mutating func advance(by frameTime: Double) -> Int {
        guard frameTime.isFinite, frameTime > 0 else { return 0 }
        accumulator += frameTime
        let due = Int((accumulator / tickInterval).rounded(.down))
        if due > maxTicksPerFrame {
            accumulator = 0
            return maxTicksPerFrame
        }
        accumulator -= Double(due) * tickInterval
        return due
    }

    /// How far between the last tick and the next one the current frame sits, in [0, 1).
    public var interpolation: Double {
        min(max(accumulator / tickInterval, 0), 0.999)
    }
}
