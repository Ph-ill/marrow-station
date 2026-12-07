import Foundation
import XCTest
@testable import MarrowSim

final class CycleClockTests: XCTestCase {
    private var clock: CycleClock!

    override func setUpWithError() throws {
        clock = CycleClock(content: try Repo.content())
    }

    func testPhaseLengthsComeFromEventsJSON() {
        XCTAssertEqual(clock.length(of: .day), 330)
        XCTAssertEqual(clock.length(of: .dusk), 45)
        XCTAssertEqual(clock.length(of: .night), 180)
        XCTAssertEqual(clock.length(of: .dawn), 45)
        XCTAssertEqual(clock.cycleLength, 600)
        XCTAssertEqual(clock.ticksPerCycle, 600 * Simulation.ticksPerSecond)
    }

    func testPhaseStarts() {
        XCTAssertEqual(clock.start(of: .day), 0)
        XCTAssertEqual(clock.start(of: .dusk), 330)
        XCTAssertEqual(clock.start(of: .night), 375)
        XCTAssertEqual(clock.start(of: .dawn), 555)
    }

    func testBoundariesAreExactInTicks() {
        let rate = UInt64(Simulation.ticksPerSecond)
        let cases: [(UInt64, Int, Phase)] = [
            (0, 1, .day),
            (330 * rate - 1, 1, .day),
            (330 * rate, 1, .dusk),
            (375 * rate - 1, 1, .dusk),
            (375 * rate, 1, .night),
            (555 * rate, 1, .dawn),
            (600 * rate - 1, 1, .dawn),
            (600 * rate, 2, .day),
            (5 * 600 * rate + 400 * rate, 6, .night),
        ]
        for (tick, cycle, phase) in cases {
            let position = clock.position(atTick: tick)
            XCTAssertEqual(position.cycle, cycle, "tick \(tick)")
            XCTAssertEqual(position.phase, phase, "tick \(tick)")
        }
    }

    func testPositionWithinPhase() {
        let position = clock.position(atSeconds: 400)
        XCTAssertEqual(position.phase, .night)
        XCTAssertEqual(position.secondsIntoPhase, 25, accuracy: 1e-9)
        XCTAssertEqual(position.phaseLength, 180)
        XCTAssertEqual(position.secondsIntoCycle, 400, accuracy: 1e-9)
        XCTAssertEqual(position.phaseProgress, 25.0 / 180.0, accuracy: 1e-9)
    }

    /// GDD M2.1: one cycle is the sum of `events.cycle.phases` ±1 s, also when stepped by the simulation.
    func testSimulationCompletesOneCycleInPhaseSum() throws {
        var sim = Simulation(content: try Repo.content(), seed: 1)
        var seen: [Phase] = []
        while sim.cyclePosition.cycle == 1 {
            if seen.last != sim.cyclePosition.phase { seen.append(sim.cyclePosition.phase) }
            sim.step()
        }
        XCTAssertEqual(seen, [.day, .dusk, .night, .dawn])
        XCTAssertEqual(sim.elapsedSeconds, 600, accuracy: 1)
    }
}
