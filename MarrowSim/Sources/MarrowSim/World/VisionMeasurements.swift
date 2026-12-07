/// A rolling window of command-buffer outcomes. Epochs reject prior-mode completions.
public struct VisionMeasurements {
    public private(set) var epoch = 0
    private var outcomes: [(id: Int, time: Double, ms: Double?)] = []
    public private(set) var failedBuffers = 0
    public init() {}
    public mutating func reset() {
        epoch += 1
        outcomes.removeAll()
        failedBuffers = 0
    }
    public mutating func record(id: Int, epoch: Int, time: Double, milliseconds: Double, succeeded: Bool) {
        guard epoch == self.epoch else { return }
        if !succeeded { failedBuffers += 1 }
        let valid = succeeded && milliseconds.isFinite && milliseconds > 0
        outcomes.append((id, time, valid ? milliseconds : nil))
        outcomes.sort { $0.id < $1.id }
        if outcomes.count > 60 { outcomes.removeFirst(outcomes.count - 60) }
    }
    public func average(at now: Double) -> Double? {
        let recent = outcomes.filter { now - $0.time <= 1 }
        guard recent.count >= 20, recent.allSatisfy({ $0.ms != nil }),
              let latest = recent.last, now - latest.time <= 0.25 else { return nil }
        return recent.reduce(0) { $0 + ($1.ms ?? 0) } / Double(recent.count)
    }
}
