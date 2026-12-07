/// Deterministic unattended collector shared by the render loop and unit tests.
public struct VisionBenchRun {
    public enum Action: Equatable { case none, measure, mode(VisionSpikeMode), done }
    private var drain = VisionBenchDrain()
    private var draining = false
    public private(set) var completionTimedOut = false
    public let order: [VisionSpikeMode] = [.off, .shader, .fallback]
    private let fast: Bool
    private var index = 0
    private var started: Double
    public private(set) var measuring = false
    private var fps: [Double] = []
    private var gpu: [Double] = []
    private var cpu: [Double] = []
    private var field: [Double] = []
    private var fill: [Double] = []
    private var failures = 0
    private var fresh = true
    public private(set) var results: [String: VisionBenchSummary] = [:]


    public init(at now: Double, fast: Bool = false) {
        self.started = now
        self.fast = fast
    }

    public mutating func recordCPU(_ value: Double, field: Double, fill: Double) {
        guard measuring else { return }
        cpu.append(value)
        self.field.append(field)
        self.fill.append(fill)
    }

    public mutating func admit(_ id: Int) -> Bool {
        measuring && drain.admit(id)
    }

    public mutating func recordGPU(id: Int, _ value: Double, succeeded: Bool) {
        guard drain.complete(id) else { return }
        if !succeeded { failures += 1 }
        if succeeded && value.isFinite && value > 0 { gpu.append(value) }
        else { fresh = false }
    }

    public mutating func advance(at now: Double, warmedUp: Bool, fps: Double, gpu: Double?) -> Action {
        if !measuring && !draining {
            // Keep the 90-frame warmup gate, then allow fresh samples to arrive, capped at five seconds.
            guard (warmedUp && gpu != nil) || now - started >= (fast ? 1 : 5) else { return .none }
            measuring = true
            started = now
            return .measure
        }
        if !draining {
            self.fps.append(fps)
            fresh = fresh && gpu != nil
            guard now - started >= (fast ? 1 : 10) else { return .none }
            measuring = false
            draining = true
            drain.close(at: now)
        }
        guard drain.ready(at: now) else { return .none }
        completionTimedOut = completionTimedOut || drain.timedOut
        fresh = fresh && !drain.timedOut
        let mode = order[index]
        let summary = VisionBenchSummary(fps: self.fps, gpu: self.gpu, cpu: cpu, field: field, fill: fill,
                                         failedBuffers: failures, fresh: fresh)
        results[mode.rawValue] = summary
        index += 1
        measuring = false
        draining = false
        drain = VisionBenchDrain()
        if index == order.count { return .done }
        self.fps = []; self.gpu = []; cpu = []; field = []; fill = []
        failures = 0
        fresh = true
        started = now
        return .mode(order[index])
    }

}
