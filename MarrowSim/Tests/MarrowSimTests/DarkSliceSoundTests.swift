import XCTest
@testable import MarrowSim

final class DarkSliceSoundTests: XCTestCase {
    private func ticks(_ seconds: Double) -> Int {
        Int((seconds * Double(Simulation.ticksPerSecond)).rounded())
    }

    private func advance(_ sim: inout DarkSlice, _ seconds: Double, _ input: DarkSlice.Input = .init()) {
        for _ in 0..<ticks(seconds) { sim.step(input) }
    }

    private func night(_ content: Content, shortCycle: Bool = true) -> DarkSlice {
        var sim = DarkSlice(content: content, shortCycle: shortCycle)
        advance(&sim, sim.clock.start(of: .night)!)
        sim.visitor = nil
        return sim
    }

    func testSirenAtEachDuskAndLoopsStopAtRunEnd() throws {
        let content = try Repo.content()
        var sim = DarkSlice(content: content)
        XCTAssertTrue(sim.soundEvents.isEmpty)
        let endTick = UInt64(ticks(2 * sim.clock.cycleLength + sim.clock.start(of: .dawn)!))
        var sirenTicks: [UInt64] = []
        while sim.tick < endTick - 2 && sim.outcome == .playing {
            let player = sim.player
            if let relay = sim.relay, relay.broken { sim.player = relay.position }
            sim.step(.init(repair: true))
            sim.player = player
            XCTAssertEqual(sim.soundEvents.first, .stationAmbience)
            if sim.soundEvents.contains(.duskSiren) { sirenTicks.append(sim.tick) }
            // Keep the test focused on phase boundaries, without losing the run to an encounter.
            sim.visitor = nil
        }
        XCTAssertEqual(sirenTicks, (0..<3).map {
            UInt64(ticks(Double($0) * sim.clock.cycleLength + sim.clock.start(of: .dusk)!))
        })
        sim.sever(0)
        sim.visitor = .init(x: 32.5, y: 56.5)
        sim.step(.init(repair: true))
        XCTAssertTrue(sim.soundEvents.contains(.repairStarted(dx: 0, dy: 0)))
        XCTAssertTrue(sim.soundEvents.contains { if case .visitorApproaching = $0 { return true }; return false })
        sim.step(.init(repair: true))
        XCTAssertEqual(sim.outcome, .survived)
        XCTAssertEqual(sim.soundEvents, [.stationAmbience, .repairStopped, .visitorSilent])
        sim.step()
        XCTAssertEqual(sim.soundEvents, [.stationAmbience], "Finished runs must not repeat one-shots or loop stops")
        let restarted = DarkSlice(content: content)
        XCTAssertTrue(restarted.soundEvents.isEmpty)
    }

    func testSnuffIsEmittedOnceAtLampPosition() throws {
        let content = try Repo.content()
        let act = content.events.events.first { $0.id == "visitor" }!.act
        let arrival = (2 - act.snuffEdgeToleranceTiles!) / (act.stepTiles! / act.stepEverySecUnwatched!)
        var sim = night(content)
        sim.player = .init(x: 41.5, y: 56.5)
        sim.visitor = .init(x: 32.5, y: 56.5)
        advance(&sim, arrival - 0.05)
        XCTAssertFalse(sim.lamps[0].snuffed)
        sim.step()
        XCTAssertTrue(sim.lamps[0].snuffed)
        XCTAssertEqual(sim.soundEvents.filter { if case .lampSnuffed = $0 { return true }; return false },
                       [.lampSnuffed(dx: -3, dy: 0)])
        sim.step()
        XCTAssertFalse(sim.soundEvents.contains { if case .lampSnuffed = $0 { return true }; return false })
    }

    func testCascadeWavePrecedesPopAndCatchUpTicksDoNotRepeatIt() throws {
        let content = try Repo.content()
        var sim = DarkSlice(content: content, shortCycle: false)
        sim.sever(0)
        advance(&sim, content.events.lampCascade.everySec - 0.05)
        XCTAssertEqual(sim.soundEvents, [.stationAmbience])
        // A renderer must consume each catch-up tick, not only the final tick's events.
        var batch: [[DarkSliceSoundEvent]] = []
        for _ in 0..<4 { sim.step(); batch.append(sim.soundEvents) }
        XCTAssertEqual(batch[0], [.stationAmbience, .cascadeWave(dx: 5, dy: 0), .lampSnuffed(dx: 5, dy: 0)])
        XCTAssertEqual(Array(batch.dropFirst()), Array(repeating: [.stationAmbience], count: 3))
    }

    func testRepairStartsOnHoldStopsOnReleaseAndChimesOnCompletion() throws {
        let content = try Repo.content()
        var sim = DarkSlice(content: content)
        sim.sever(0)
        sim.step(.init(repair: true))
        XCTAssertEqual(sim.soundEvents, [.stationAmbience, .repairStarted(dx: 0, dy: 0)])
        sim.step(.init(repair: true))
        XCTAssertEqual(sim.soundEvents, [.stationAmbience], "Holding must not restart the loop")
        sim.step()
        XCTAssertEqual(sim.soundEvents, [.stationAmbience, .repairStopped])
        sim.step()
        XCTAssertEqual(sim.soundEvents, [.stationAmbience])
        sim.step(.init(repair: true))
        XCTAssertEqual(sim.soundEvents, [.stationAmbience, .repairStarted(dx: 0, dy: 0)])
        advance(&sim, content.buildings.building("lamp")!.repair!.sec - 0.1, .init(repair: true))
        XCTAssertTrue(sim.lamps[0].severed)
        sim.step(.init(repair: true))
        XCTAssertEqual(sim.soundEvents, [.stationAmbience, .repairStopped, .lampRelit(dx: 0, dy: 0)])
        XCTAssertFalse(sim.lamps[0].severed)
        sim.step(.init(repair: true))
        XCTAssertEqual(sim.soundEvents, [.stationAmbience])
    }

    func testRepairRequiresNearbyBrokenLampAndStopsWhenWalkingAway() throws {
        let content = try Repo.content()
        var sim = DarkSlice(content: content)
        sim.step(.init(repair: true))
        XCTAssertEqual(sim.soundEvents, [.stationAmbience])
        sim.sever(1)
        sim.step(.init(repair: true))
        XCTAssertEqual(sim.soundEvents, [.stationAmbience], "The broken lamp is out of reach")
        sim.player = .init(x: 42.5, y: 56.5)
        sim.step(.init(repair: true))
        XCTAssertEqual(sim.soundEvents, [.stationAmbience, .repairStarted(dx: 1, dy: 0)])
        sim.player = .init(x: 40.5, y: 56.5)
        sim.step(.init(repair: true))
        XCTAssertEqual(sim.soundEvents, [.stationAmbience, .repairStopped])
    }

    func testVisitorDroneTracksApproachAndGoesSilentWhenWatched() throws {
        let content = try Repo.content()
        var sim = night(content)
        sim.player = .init(x: 41.5, y: 56.5)
        sim.visitor = .init(x: 41.5, y: 51.5)
        for _ in 0..<2 {
            let before = try XCTUnwrap(sim.visitor)
            sim.step()
            let after = try XCTUnwrap(sim.visitor)
            XCTAssertGreaterThan(after.y, before.y)
            XCTAssertEqual(sim.soundEvents, [.stationAmbience, .visitorApproaching(dx: 0, dy: after.y - sim.player.y)])
        }
        sim.step(.init(aim: .pi / 2))
        XCTAssertTrue(sim.visitorWatched)
        XCTAssertEqual(sim.soundEvents, [.stationAmbience, .visitorSilent])
        sim.step(.init(aim: .pi / 2))
        XCTAssertEqual(sim.soundEvents, [.stationAmbience])
        sim.step()
        let visitor = try XCTUnwrap(sim.visitor)
        XCTAssertEqual(sim.soundEvents, [.stationAmbience, .visitorApproaching(dx: 0, dy: visitor.y - sim.player.y)])
    }

    func testOccludedVisitorRemainsAudibleEvenInsideCone() throws {
        let content = try Repo.content()
        var sim = night(content)
        sim.player = .init(x: 43.5, y: 10.5)
        sim.visitor = .init(x: 48.5, y: 10.5)
        sim.step()
        XCTAssertFalse(sim.visitorWatched, "The rock wall blocks sight of the foot")
        let visitor = try XCTUnwrap(sim.visitor)
        XCTAssertGreaterThan(sim.coneAmount(at: visitor), 0.02)
        XCTAssertEqual(sim.soundEvents, [.stationAmbience, .visitorApproaching(dx: visitor.x - sim.player.x, dy: visitor.y - sim.player.y)])
    }

    func testVisitorBanishmentAndTimeoutStopDrone() throws {
        let content = try Repo.content()
        var sim = night(content)
        sim.visitor = .init(x: 32.5, y: 56.5)
        sim.step()
        sim.visitor = .init(x: 38.5, y: 56.5) // Lit lamp pool banishes it.
        sim.step()
        XCTAssertNil(sim.visitor)
        XCTAssertEqual(sim.soundEvents, [.stationAmbience, .visitorSilent])

        sim = night(content, shortCycle: false) // Long Night separates timeout from Dawn.
        sim.player = .init(x: 41.5, y: 56.5)
        sim.visitor = .init(x: 41.5, y: 51.5)
        let timeout = content.events.events.first { $0.id == "visitor" }!.act.timeoutSec!
        advance(&sim, timeout - 0.1, .init(aim: .pi / 2))
        sim.step() // Look away immediately before timeout.
        XCTAssertNotNil(sim.visitor)
        XCTAssertTrue(sim.soundEvents.contains { if case .visitorApproaching = $0 { return true }; return false })
        sim.step()
        XCTAssertEqual(sim.cyclePosition.phase, .night)
        XCTAssertNil(sim.visitor)
        XCTAssertEqual(sim.soundEvents, [.stationAmbience, .visitorSilent])
    }

    func testTakenStopsLoopsAndWakeGaspFiresOnceUntilFinalDown() throws {
        let content = try Repo.content()
        var sim = night(content)
        for down in 1...DarkSlice.downsToLose {
            sim.sever(0)
            sim.player = DarkSlice.lampLineStart
            sim.visitor = .init(x: 37.25, y: 56.5)
            sim.step(.init(repair: true))
            XCTAssertTrue(sim.soundEvents.contains(.repairStarted(dx: 0, dy: 0)))
            // Let it follow its existing route into Reach before the two-second repair completes.
            for _ in 0..<ticks(1) {
                if sim.health == .down { break }
                sim.step(.init(repair: true))
            }
            XCTAssertEqual(sim.health, .down)
            XCTAssertEqual(sim.downCause, .taken)
            XCTAssertTrue(sim.soundEvents.contains(.repairStopped))
            XCTAssertEqual(sim.soundEvents.last, .visitorSilent)
            let stings = sim.soundEvents.filter { if case .taken = $0 { return true }; return false }
            XCTAssertEqual(stings.count, 1)
            guard case let .taken(dx, dy) = try XCTUnwrap(stings.first) else { return XCTFail("Missing Reach sting") }
            XCTAssertLessThan(dx, 0)
            XCTAssertEqual(dy, 0)
            if down < DarkSlice.downsToLose {
                advance(&sim, sim.downWakeAfterSec - 0.05)
                XCTAssertEqual(sim.health, .down)
                XCTAssertFalse(sim.soundEvents.contains(.wakeGasp))
                sim.step()
                XCTAssertEqual(sim.health, .hurt)
                XCTAssertEqual(sim.soundEvents, [.stationAmbience, .wakeGasp])
                sim.step()
                XCTAssertEqual(sim.soundEvents, [.stationAmbience])
            }
        }
        XCTAssertEqual(sim.outcome, .lost)
        advance(&sim, sim.downWakeAfterSec)
        XCTAssertEqual(sim.health, .down)
        XCTAssertEqual(sim.soundEvents, [.stationAmbience], "A lost run never replays the sting or wakes")
    }
}
