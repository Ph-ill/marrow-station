import XCTest
@testable import MarrowSim

final class VisionBenchDrainTests: XCTestCase {
    func testDelayedFinalCompletionIsIncluded() {
        var drain = VisionBenchDrain()
        XCTAssertTrue(drain.admit(1))
        XCTAssertTrue(drain.admit(2))
        XCTAssertTrue(drain.complete(1))
        drain.close(at: 10)
        XCTAssertFalse(drain.admit(3))
        XCTAssertFalse(drain.ready(at: 11))
        XCTAssertTrue(drain.complete(2))
        XCTAssertFalse(drain.complete(2))
        XCTAssertTrue(drain.ready(at: 12))
        XCTAssertFalse(drain.timedOut)
        let summary = VisionBenchSummary(fps: [60], gpu: Array(repeating: 3, count: 20) + [99],
                                         cpu: [], field: [], fill: [], failedBuffers: 0, fresh: !drain.timedOut)
        XCTAssertEqual(summary.samples, 21)
        XCTAssertEqual(summary.frame_gpu_ms_avg!, 159.0 / 21, accuracy: 0.0001)
    }

    func testFailedFinalCompletionCannotPass() {
        var drain = VisionBenchDrain()
        var gpu = Array(repeating: 3.0, count: 20)
        var failures = 0
        XCTAssertTrue(drain.admit(99))
        drain.close(at: 10)
        XCTAssertFalse(drain.ready(at: 11))
        // The completion path must accept failure as well as success while admission is closed.
        if drain.complete(99) { failures += 1; gpu.append(0) }
        XCTAssertTrue(drain.ready(at: 12))
        let summary = VisionBenchSummary(fps: [60], gpu: gpu, cpu: [], field: [], fill: [],
                                         failedBuffers: failures, fresh: !drain.timedOut)
        XCTAssertEqual(summary.failed_buffers, 1)
        XCTAssertFalse(summary.fresh)
        XCTAssertEqual(summary.verdict(mode: .shader, baseline: nil), .missingSamples)
    }

    func testMissingCompletionTimesOutInconclusively() {
        var drain = VisionBenchDrain()
        XCTAssertTrue(drain.admit(1))
        drain.close(at: 10)
        XCTAssertFalse(drain.ready(at: 14.99))
        XCTAssertTrue(drain.ready(at: 15))
        XCTAssertTrue(drain.timedOut)
    }

    func testConfigurationInvalidatesOFFAndPendingEpoch() {
        var metrics = VisionMeasurements()
        XCTAssertTrue(metrics.configure("844x390:2532x1170:1000:4:true"))
        metrics.reset(mode: .off)
        for id in 0..<20 {
            metrics.record(id: id, epoch: metrics.epoch, time: 1, milliseconds: 4, succeeded: true)
        }
        metrics.reset(mode: .shader, at: 1)
        XCTAssertEqual(metrics.baseline, 4)
        let oldEpoch = metrics.epoch
        XCTAssertFalse(metrics.configure("844x390:2532x1170:1000:4:true"))
        XCTAssertTrue(metrics.configure("600x300:1800x900:1000:4:true"))
        XCTAssertNil(metrics.baseline)
        metrics.record(id: 100, epoch: oldEpoch, time: 1, milliseconds: 4, succeeded: true)
        XCTAssertNil(metrics.average(at: 1))
        XCTAssertTrue(metrics.configure("600x300:1800x900:999:4:true"))
        XCTAssertNil(metrics.baseline)
    }
}
