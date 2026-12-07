import XCTest
@testable import MarrowSim

final class VisionBenchmarkTests: XCTestCase {
    private func summary(_ gpu: [Double] = Array(repeating: 4, count: 20),
                         fps: [Double] = [60, 59], fresh: Bool = true, failures: Int = 0) -> VisionBenchSummary {
        VisionBenchSummary(fps: fps, gpu: gpu, cpu: [1, 3], field: [2, 4], fill: [3, 5],
                           failedBuffers: failures, fresh: fresh)
    }

    func testFixedWindowStatistics() {
        let result = summary((1...100).map { Double($0) })
        XCTAssertEqual(result.displayed_fps_avg, 59.5)
        XCTAssertEqual(result.fps_min, 59)
        XCTAssertEqual(result.frame_gpu_ms_avg, 50.5)
        XCTAssertEqual(result.frame_gpu_ms_p95, 95)
        XCTAssertEqual(result.cpu_ms_avg, 2)
        XCTAssertEqual(result.field_ms, 3)
        XCTAssertEqual(result.fill_ms, 4)
        XCTAssertEqual(result.samples, 100)
    }

    func testBaselineAndBothModeVerdicts() {
        let baseline = summary(Array(repeating: 3, count: 20))
        XCTAssertEqual(baseline.verdict(mode: .off, baseline: nil), .baseline)
        for mode in [VisionSpikeMode.shader, .fallback] {
            XCTAssertEqual(summary().verdict(mode: mode, baseline: baseline), .passDelta)
            XCTAssertEqual(summary(Array(repeating: 5, count: 20)).verdict(mode: mode, baseline: baseline), .failDelta)
            XCTAssertEqual(summary(fps: [58]).verdict(mode: mode, baseline: baseline), .failFPS)
            XCTAssertEqual(summary().verdict(mode: mode, baseline: summary(fresh: false)), .inconclusive)
            XCTAssertEqual(summary(fresh: false).verdict(mode: mode, baseline: baseline), .missingSamples)
            XCTAssertEqual(summary(failures: 1).verdict(mode: mode, baseline: baseline), .missingSamples)
            XCTAssertEqual(summary([]).verdict(mode: mode, baseline: baseline), .missingSamples)
            XCTAssertEqual(summary([.nan, .infinity, -1]).verdict(mode: mode, baseline: baseline), .missingSamples)
            XCTAssertEqual(summary(Array(repeating: 1, count: 20)).verdict(mode: mode, baseline: nil), .passWholeFrame)
            XCTAssertEqual(summary(fps: []).verdict(mode: mode, baseline: baseline), .missingSamples)
        }
    }
}
