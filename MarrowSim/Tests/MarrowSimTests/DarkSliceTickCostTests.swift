import XCTest
@testable import MarrowSim

final class DarkSliceTickCostTests: XCTestCase {
    func testThreeNightTickCost() throws {
        var sim = DarkSlice(content: try Repo.content())
        let clock = ContinuousClock()
        var samples: [Double] = []
        // Each trip into the dark gives the Visitor time to snuff the first lamp.
        for run in DarkSliceScripts().errands {
            for _ in 0..<run.ticks {
                let start = clock.now
                sim.step(run.input)
                let elapsed = start.duration(to: clock.now).components
                samples.append(Double(elapsed.seconds) * 1e6 + Double(elapsed.attoseconds) / 1e12)
            }
        }
        samples.sort()
        let average = samples.reduce(0, +) / Double(samples.count)
        let p95 = samples[Int(ceil(Double(samples.count) * 0.95)) - 1]
        print(String(format: "DarkSlice %d ticks (µs) avg %.2f p95 %.2f max %.2f",
                     samples.count, average, p95, samples.last!))
        XCTAssertLessThan(average, 20_000)
    }
}
