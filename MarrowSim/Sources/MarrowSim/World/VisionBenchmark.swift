import Foundation

/// Fixed-window aggregation. Missing cadence is zero; missing/stale GPU checkpoints cannot pass.
public struct VisionBenchSummary: Codable {
    public let displayed_fps_avg: Double
    public let fps_min: Double
    public let frame_gpu_ms_avg: Double?
    public let frame_gpu_ms_p95: Double?
    public let cpu_ms_avg: Double
    public let field_ms: Double
    public let fill_ms: Double
    public let failed_buffers: Int
    public let samples: Int
    public let fresh: Bool

    public init(fps: [Double], gpu: [Double], cpu: [Double], field: [Double], fill: [Double],
                failedBuffers: Int, fresh: Bool) {
        func mean(_ values: [Double]) -> Double {
            values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
        }
        let valid = gpu.filter { $0.isFinite && $0 > 0 }.sorted()
        displayed_fps_avg = mean(fps)
        fps_min = fps.min() ?? 0
        frame_gpu_ms_avg = valid.isEmpty ? nil : mean(valid)
        frame_gpu_ms_p95 = valid.isEmpty ? nil : valid[Int(ceil(Double(valid.count) * 0.95)) - 1]
        cpu_ms_avg = mean(cpu)
        field_ms = mean(field)
        fill_ms = mean(fill)
        failed_buffers = failedBuffers
        samples = valid.count
        self.fresh = fresh && !fps.isEmpty && valid.count >= 20 && failedBuffers == 0
    }

    public func verdict(mode: VisionSpikeMode, baseline: VisionBenchSummary?) -> VisionVerdict {
        VisionVerdict.evaluate(mode: mode, warmedUp: true, fps: displayed_fps_avg,
                               gpu: fresh ? frame_gpu_ms_avg : nil,
                               baseline: baseline?.fresh == true ? baseline?.frame_gpu_ms_avg : nil)
    }
}
