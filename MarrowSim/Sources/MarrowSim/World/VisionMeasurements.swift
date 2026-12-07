public enum VisionSpikeMode: String, CaseIterable {
    case shader = "SHADER", fallback = "FALLBACK", off = "OFF"

    public var next: Self {
        switch self {
        case .shader: return .fallback
        case .fallback: return .off
        case .off: return .shader
        }
    }
}

/// Pure acceptance logic shared by both vision modes. OFF only measures the baseline.
public enum VisionVerdict: Equatable {
    case warming, missingSamples, baseline, failFPS, passWholeFrame, passDelta, failDelta, inconclusive

    public static func evaluate(mode: VisionSpikeMode, warmedUp: Bool, fps: Double,
                                gpu: Double?, baseline: Double?) -> Self {
        guard warmedUp else { return .warming }
        guard let gpu, gpu.isFinite, gpu > 0 else { return .missingSamples }
        if mode == .off { return .baseline }
        guard fps >= 59 else { return .failFPS }
        if gpu <= 1.5 { return .passWholeFrame }
        guard let baseline, baseline.isFinite, baseline > 0 else { return .inconclusive }
        return gpu - baseline <= 1.5 ? .passDelta : .failDelta
    }

    public var text: String {
        switch self {
        case .warming: return "warming"
        case .missingSamples: return "fresh successful GPU samples required · no pass"
        case .baseline: return "OFF baseline · vision shader disabled"
        case .failFPS: return "FAIL displayed fps (need ≥ 59)"
        case .passWholeFrame: return "PASS · whole-frame upper bound ≤ 1.5 ms"
        case .passDelta: return "PASS · shader delta ≤ 1.5 ms"
        case .failDelta: return "FAIL · shader delta > 1.5 ms"
        case .inconclusive: return "GPU inconclusive · measure OFF baseline after warmup"
        }
    }
}

/// A rolling window of command-buffer outcomes. Epochs reject prior-mode completions.
public struct VisionMeasurements {
    public private(set) var epoch = 0
    public private(set) var mode: VisionSpikeMode = .shader
    /// Latest valid post-warmup OFF average in this measurement session.
    public private(set) var baseline: Double?
    private var outcomes: [(id: Int, time: Double, ms: Double?)] = []
    public private(set) var failedBuffers = 0
    private var configuration: String?
    public init() {}
    /// Called before admitting a frame. Both active measurements and OFF belong to this config.
    @discardableResult
    public mutating func configure(_ value: String) -> Bool {
        guard configuration != value else { return false }
        configuration = value
        reset(mode: mode)
        baseline = nil
        return true
    }
    public mutating func reset(mode: VisionSpikeMode = .shader, at now: Double? = nil) {
        if self.mode == .off, let now { baseline = average(at: now) }
        self.mode = mode
        if mode == .off { baseline = nil }
        epoch += 1
        outcomes.removeAll()
        failedBuffers = 0
    }
    public mutating func record(id: Int, epoch: Int, time: Double, milliseconds: Double, succeeded: Bool, warmedUp: Bool = true) {
        guard epoch == self.epoch else { return }
        if !succeeded { failedBuffers += 1 }
        guard warmedUp else { return }
        let valid = succeeded && milliseconds.isFinite && milliseconds > 0
        outcomes.append((id, time, valid ? milliseconds : nil))
        outcomes.sort { $0.id < $1.id }
        if outcomes.count > 60 { outcomes.removeFirst(outcomes.count - 60) }
        if mode == .off { baseline = average(at: time) }
    }
    public func average(at now: Double) -> Double? {
        let recent = outcomes.filter { now - $0.time <= 1 }
        guard recent.count >= 20, recent.allSatisfy({ $0.ms != nil }),
              let latest = recent.last, now - latest.time <= 0.25 else { return nil }
        return recent.reduce(0) { $0 + ($1.ms ?? 0) } / Double(recent.count)
    }
}
