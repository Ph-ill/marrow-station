import XCTest
@testable import MarrowSim

final class VisionBenchRunTests: XCTestCase {
    private func closingRun() -> VisionBenchRun {
        var run = VisionBenchRun(at: 0, fast: true)
        XCTAssertEqual(run.advance(at: 1, warmedUp: true, fps: 60, gpu: 3), .measure)
        for id in 0..<20 {
            XCTAssertTrue(run.admit(id))
            run.recordCPU(1, field: 2, fill: 3)
            run.recordGPU(id: id, 3, succeeded: true)
        }
        XCTAssertTrue(run.admit(20))
        XCTAssertEqual(run.advance(at: 2, warmedUp: true, fps: 60, gpu: 3), .none)
        XCTAssertFalse(run.measuring)
        XCTAssertFalse(run.admit(21))
        XCTAssertTrue(run.results.isEmpty)
        return run
    }

    func testLateSlowFinalBufferIncludedBeforeTransition() {
        var run = closingRun()
        XCTAssertEqual(run.advance(at: 3, warmedUp: true, fps: 60, gpu: 3), .none)
        run.recordGPU(id: 20, 99, succeeded: true)
        XCTAssertEqual(run.advance(at: 3.1, warmedUp: true, fps: 60, gpu: 3), .mode(.shader))
        let off = run.results["OFF"]!
        XCTAssertEqual(off.samples, 21)
        XCTAssertEqual(off.frame_gpu_ms_avg!, 159.0 / 21, accuracy: 0.0001)
        XCTAssertTrue(off.fresh)
        // Duplicate and non-admitted completions cannot affect the next mode.
        run.recordGPU(id: 20, 999, succeeded: true)
        run.recordGPU(id: 21, 999, succeeded: true)
        XCTAssertEqual(run.results["OFF"]!.samples, 21)
    }

    func testLateFailedFinalBufferInvalidatesSummary() {
        var run = closingRun()
        run.recordGPU(id: 20, 0, succeeded: false)
        XCTAssertEqual(run.advance(at: 3, warmedUp: true, fps: 60, gpu: 3), .mode(.shader))
        XCTAssertEqual(run.results["OFF"]!.failed_buffers, 1)
        XCTAssertFalse(run.results["OFF"]!.fresh)
    }

    func testMissingFinalCompletionMarksRunInconclusive() {
        var run = closingRun()
        XCTAssertEqual(run.advance(at: 6.99, warmedUp: true, fps: 60, gpu: 3), .none)
        XCTAssertEqual(run.advance(at: 7, warmedUp: true, fps: 60, gpu: 3), .mode(.shader))
        XCTAssertTrue(run.completionTimedOut)
        XCTAssertFalse(run.results["OFF"]!.fresh)
    }
}
