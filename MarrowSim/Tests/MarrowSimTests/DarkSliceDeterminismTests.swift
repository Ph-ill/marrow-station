import XCTest
@testable import MarrowSim

struct DarkSliceScripts {
    typealias Run = DarkSliceReplay.Run
    let watch = DarkSlice.Input(aim: .pi)
    let repair = DarkSlice.Input(aim: .pi, repair: true)

    // From the lamp line to the Hold doorway at x=49, then south to each night's relay.
    // Return by the same route and relight the first lamp until Dawn.
    func errand(_ night: Int) -> [Run] {
        let south = 65 - night * 5, west = night * 5
        return [
            Run(55, .init(walkX: 1)), Run(south, .init(walkY: 1)), Run(west, .init(walkX: -1)),
            Run(80, repair),
            Run(west, .init(walkX: 1)), Run(south, .init(walkY: -1)), Run(55, .init(walkX: -1)),
            Run(1480, repair)
        ]
    }

    var idle: [Run] {
        [Run(360), Run(1800, watch), Run(480), Run(1800, watch), Run(480), Run(1800, watch)]
    }
    var errands: [Run] { [Run(360)] + errand(0) + [Run(480)] + errand(1) + [Run(480)] + errand(2) }
    var wander: [Run] {
        [Run(360)] + errand(0) + [Run(480), Run(55, .init(walkX: 1)), Run(65, .init(walkY: 1)),
                                  Run(1680, watch), Run(480), Run(1800, watch)]
    }
    var camp: [Run] {
        [Run(534), Run(25, .init(walkX: 1, aim: .pi)), Run(1601, repair),
         Run(480), Run(1800, repair), Run(480), Run(1800, repair)]
    }

}

final class DarkSliceDeterminismTests: XCTestCase {
    let scripts = DarkSliceScripts()

    private func check(_ runs: [DarkSliceReplay.Run], _ hashes: [UInt64: UInt64], final: UInt64,
                       file: StaticString = #filePath, line: UInt = #line) throws {
        let content = try Repo.content()
        let log = DarkSliceReplay(runs)
        for _ in 0..<2 {
            let result = log.replay(content: content, checkpoints: Set(hashes.keys))
            XCTAssertEqual(result.hashes, hashes, file: file, line: line)
            XCTAssertEqual(result.finalHash, final, file: file, line: line)
        }
    }

    func testIdleLosesThreeRelays() throws {
        try check(scripts.idle, [
            360: 10234307468449309300, 2160: 1804111287779159338, 4920: 8275594410633606054
        ], final: 9263909021757008548)
    }

    func testRepairEveryRelayAndSurvive() throws {
        try check(scripts.errands, [
            500: 664207295015979503, 560: 17932886760386464383,
            2840: 10944143561617067083, 5120: 17159616732197449705
        ], final: 12936631501578690259)
    }

    func testDownAndWakeInSecondNight() throws {
        try check(scripts.wander, [
            2814: 14315411064289279792, 3152: 14824404018229600519,
            3552: 9243088487133874031, 4440: 16133588696957450464
        ], final: 14023309556191129668)
    }

    func testCampAtSecondLampAfterSnuffAndRepairCascadeDamage() throws {
        try check(scripts.camp, [
            534: 7790331522540414157, 1134: 16788474201990529555,
            1174: 15577369771986300778, 4960: 1001904792849815353
        ], final: 17194248170769109096)
    }

    func testHashCoverage() throws {
        let sim = DarkSlice(content: try Repo.content())
        let hashed = [
            "relay", "player", "lamps", "visitor", "field", "health", "holdTelegraph", "captions",
            "soundEvents", "tick", "aim", "inside", "downRemainingSec", "downs", "downCause", "outcome",
            "cascadeTicks", "cascadeTarget", "snuffTicks", "visitorTicks", "visitorWaypoint",
            "visitorDestination", "exposureTicks", "safeTicks", "repairTicks", "repairTarget",
            "downTicks", "enteredNight", "visitorSoundActive"
        ]
        let fixed = ["grid", "clock", "ground", "content", "visitorAct"]
        XCTAssertEqual(Mirror(reflecting: sim).children.compactMap(\.label).sorted(), (hashed + fixed).sorted(),
                       "Review each new DarkSlice property for stateHash coverage and classify it here.")
    }

    func testCopyAndDivergence() throws {
        var sim = DarkSlice(content: try Repo.content())
        for _ in 0..<450 { sim.step() }
        var copy = sim
        for _ in 0..<300 {
            sim.step()
            copy.step()
        }
        XCTAssertEqual(sim.stateHash, copy.stateHash)
        copy.remember(x: 38, y: 56)
        XCTAssertNotEqual(sim.stateHash, copy.stateHash)
        copy = sim
        sim.step()
        copy.step(scripts.watch)
        XCTAssertNotEqual(sim.stateHash, copy.stateHash)
    }
}
