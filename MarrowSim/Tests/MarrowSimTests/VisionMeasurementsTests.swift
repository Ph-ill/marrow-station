import XCTest
@testable import MarrowSim

final class VisionMeasurementsTests: XCTestCase {
    func testModeCycle() {
        XCTAssertEqual(VisionSpikeMode.shader.next, .fallback)
        XCTAssertEqual(VisionSpikeMode.fallback.next, .off)
        XCTAssertEqual(VisionSpikeMode.off.next, .shader)
    }

    func testVerdictsForBothVisionModes() {
        for mode in [VisionSpikeMode.shader, .fallback] {
            func verdict(_ fps: Double = 60, _ gpu: Double? = 4, _ baseline: Double? = nil,
                         warmedUp: Bool = true) -> VisionVerdict {
                .evaluate(mode: mode, warmedUp: warmedUp, fps: fps, gpu: gpu, baseline: baseline)
            }
            XCTAssertEqual(verdict(warmedUp: false), .warming)
            XCTAssertEqual(verdict(60, nil, 3), .missingSamples)
            XCTAssertEqual(verdict(60, .nan, 3), .missingSamples)
            XCTAssertEqual(verdict(58.99, 1, 3), .failFPS)
            XCTAssertEqual(verdict(59, 1.5), .passWholeFrame)
            XCTAssertEqual(verdict(60, 1.5001), .inconclusive)
            XCTAssertEqual(verdict(), .inconclusive)
            XCTAssertEqual(verdict(59, 4.5, 3), .passDelta)
            XCTAssertEqual(verdict(60, 4.5001, 3), .failDelta)
            XCTAssertEqual(verdict(60, 2, 3), .passDelta) // Preserve a negative measured delta.
            XCTAssertEqual(verdict(58, 4, 3), .failFPS)
        }
        XCTAssertEqual(VisionVerdict.evaluate(mode: .off, warmedUp: true, fps: 10, gpu: 4, baseline: nil), .baseline)
    }

    func testOFFBaselineWarmupEpochFreshnessAndRetention() {
        var metrics = VisionMeasurements()
        metrics.reset(mode: .off)
        let offEpoch = metrics.epoch
        func record(_ id: Int, epoch: Int? = nil, time: Double = 1, ms: Double = 3,
                    succeeded: Bool = true, warmedUp: Bool = true) {
            metrics.record(id: id, epoch: epoch ?? offEpoch, time: time, milliseconds: ms,
                           succeeded: succeeded, warmedUp: warmedUp)
        }
        for id in 0..<90 { record(id, warmedUp: false) }
        XCTAssertNil(metrics.baseline)
        XCTAssertNil(metrics.average(at: 1))
        for id in 90..<110 { record(id, epoch: 0) } // Late SHADER callbacks cannot seed OFF.
        XCTAssertNil(metrics.baseline)
        for id in 110..<129 { record(id) }
        XCTAssertNil(metrics.baseline)
        record(129)
        XCTAssertEqual(metrics.baseline, 3)
        XCTAssertNil(metrics.average(at: 1.3))
        record(130, time: 3) // An isolated fresh completion cannot revive stale OFF samples.
        XCTAssertNil(metrics.baseline)
        for id in 131..<150 { record(id, time: 3) }
        XCTAssertEqual(metrics.baseline, 3)
        record(150, time: 3, succeeded: false)
        XCTAssertNil(metrics.baseline)
        for id in 151..<211 { record(id, time: 4) }
        XCTAssertEqual(metrics.baseline, 3)
        metrics.reset(mode: .shader, at: 4)
        record(211, time: 4, ms: 99) // Late OFF callback cannot change the saved baseline.
        XCTAssertEqual(metrics.baseline, 3)
        XCTAssertNil(metrics.average(at: 4))
        metrics.reset(mode: .fallback)
        XCTAssertEqual(metrics.baseline, 3)
        metrics.reset(mode: .off) // A new OFF visit must establish its own fresh baseline.
        XCTAssertNil(metrics.baseline)
        for id in 212..<232 {
            metrics.record(id: id, epoch: metrics.epoch, time: 5, milliseconds: 3, succeeded: true)
        }
        XCTAssertEqual(metrics.baseline, 3)
        metrics.reset(mode: .shader, at: 5.3)
        XCTAssertNil(metrics.baseline) // OFF must still be fresh when leaving it.
        XCTAssertNil(VisionMeasurements().baseline) // Baselines never cross sessions.
    }
}
