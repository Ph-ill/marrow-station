import XCTest
@testable import MarrowSim

final class DarkSliceTests: XCTestCase {
    private func advance(_ sim: inout DarkSlice, _ seconds: Double, _ input: DarkSlice.Input = .init()) {
        for _ in 0..<Int((seconds * Double(Simulation.ticksPerSecond)).rounded()) { sim.step(input) }
    }
    private func night(_ content: Content) -> DarkSlice {
        var sim = DarkSlice(content: content)
        advance(&sim, sim.clock.start(of: .night)!)
        sim.visitor = nil
        return sim
    }
    func testCascadeIntervalAndRepairStopsIt() throws {
        let content = try Repo.content()
        let interval = content.events.lampCascade.everySec
        var sim = DarkSlice(content: content, shortCycle: false)
        sim.sever(0)
        advance(&sim, interval - 0.05)
        XCTAssertEqual(sim.lamps.filter(\.severed).count, 1)
        sim.step()
        XCTAssertTrue(sim.lamps[1].severed)
        XCTAssertFalse(sim.lamps[2].severed)
        advance(&sim, interval)
        XCTAssertTrue(sim.lamps[2].severed)

        var repaired = DarkSlice(content: content, shortCycle: false)
        repaired.sever(0)
        let repairSec = content.buildings.building("lamp")!.repair!.sec
        advance(&repaired, repairSec - 0.05, .init(repair: true))
        XCTAssertTrue(repaired.lamps[0].severed)
        repaired.step(.init(repair: true))
        XCTAssertFalse(repaired.lamps[0].severed)
        advance(&repaired, interval * 2)
        XCTAssertFalse(repaired.lamps.contains(where: \.severed))
    }
    func testCascadeFlickersForFullWarningBeforeSevering() throws {
        let content = try Repo.content()
        let cascade = content.events.lampCascade
        var sim = DarkSlice(content: content, shortCycle: false)
        sim.sever(0)
        advance(&sim, cascade.everySec - cascade.flickerSec - 0.05)
        XCTAssertFalse(sim.lamps.contains(where: \.flickering))
        sim.step()
        for _ in 0..<Int(cascade.flickerSec * Double(Simulation.ticksPerSecond)) {
            XCTAssertTrue(sim.lamps[1].flickering)
            XCTAssertFalse(sim.lamps[1].severed)
            XCTAssertEqual(sim.lamps.filter(\.flickering).count, 1)
            sim.step()
        }
        XCTAssertTrue(sim.lamps[1].severed)
        XCTAssertFalse(sim.lamps.contains(where: \.flickering))

        // A snuff during the warning must not make the next lamp sever without warning.
        var interrupted = DarkSlice(content: content, shortCycle: false)
        interrupted.sever(0)
        advance(&interrupted, cascade.everySec - 0.05)
        interrupted.sever(1, snuffed: true)
        interrupted.step()
        XCTAssertFalse(interrupted.lamps[2].severed)
        XCTAssertFalse(interrupted.lamps[2].flickering)

        // Completing a repair cancels the pending warning as well as the cascade.
        var repaired = DarkSlice(content: content, shortCycle: false)
        repaired.sever(0)
        let repairSec = content.buildings.building("lamp")!.repair!.sec
        advance(&repaired, cascade.everySec - repairSec - 0.05)
        advance(&repaired, repairSec - 0.05, .init(repair: true))
        XCTAssertTrue(repaired.lamps[1].flickering)
        repaired.step(.init(repair: true))
        XCTAssertFalse(repaired.lamps.contains(where: \.flickering))
        XCTAssertFalse(repaired.lamps.contains(where: \.severed))
    }
    func testRepairRequiresAdjacencyAndContinuousAction() throws {
        let content = try Repo.content()
        var sim = DarkSlice(content: content)
        sim.sever(0)
        sim.player = .init(x: 50.5, y: 50.5)
        advance(&sim, 3, .init(repair: true))
        XCTAssertTrue(sim.lamps[0].severed)
        sim.player = .init(x: 38.5, y: 56.5)
        advance(&sim, 1, .init(repair: true))
        sim.step()
        advance(&sim, 1, .init(repair: true))
        XCTAssertTrue(sim.lamps[0].severed)
    }
    func testUnwatchedWalksToLightEdgeBeforeSnuffing() throws {
        let content = try Repo.content()
        let act = content.events.events.first { $0.id == "visitor" }!.act
        var sim = night(content)
        let start = TilePosition(x: 32.5, y: 56.5)
        let edge = TilePosition(x: 34.5, y: 56.5)
        sim.visitor = start
        XCTAssertNotEqual(sim.classify(sim.light(at: edge)), .lit)
        XCTAssertEqual(sim.classify(sim.light(at: .init(x: 35.5, y: 56.5))), .lit)
        // Six tiles from the lamp but two from its edge: arrival, not a remote timer,
        // controls the snuff. Every intermediate position must survive all lamp light.
        let travelSec = (edge.x - start.x - act.snuffEdgeToleranceTiles!)
            / (act.stepTiles! / act.stepEverySecUnwatched!)
        advance(&sim, travelSec - 0.05)
        XCTAssertFalse(sim.lamps.contains(where: \.severed))
        for _ in 0..<3 {
            sim.step()
            let visitor = try XCTUnwrap(sim.visitor)
            XCTAssertNotEqual(sim.classify(sim.light(at: visitor)), .lit)
            if sim.lamps[0].snuffed { break }
        }
        XCTAssertTrue(sim.lamps[0].snuffed)
        let arrived = try XCTUnwrap(sim.visitor)
        XCTAssertLessThanOrEqual(hypot(arrived.x - edge.x, arrived.y - edge.y), act.snuffEdgeToleranceTiles! + 1e-8)
        XCTAssertGreaterThan(hypot(arrived.x - 38.5, arrived.y - 56.5), 1)
        XCTAssertEqual(sim.lamps.filter(\.severed).count, 1)
        sim.step()
        XCTAssertGreaterThan(try XCTUnwrap(sim.visitor).x, arrived.x, "After snuffing it resumes creeping toward the player")
    }
    func testSkipsNearerLampWhoseLightEdgeIsOutsideSealedStation() throws {
        let content = try Repo.content()
        var sim = night(content)
        // The nearer lamp is outside the sealed station. Its closest dim/dark
        // walkable tiles are outside too; the farther lamp has an interior edge.
        sim.lamps = [.init(x: 24, y: 52), .init(x: 36, y: 56)]
        sim.player = .init(x: 38.5, y: 56.5)
        sim.visitor = .init(x: 30.5, y: 53.5)
        for _ in 0..<400 {
            sim.step()
            XCTAssertFalse(sim.lamps[0].snuffed)
            if sim.lamps[1].snuffed { break }
        }
        XCTAssertTrue(sim.lamps[1].snuffed, "Must select the farther lamp with a reachable edge")
    }
    func testAnyLampLightBanishesVisitorIncludingItsTarget() throws {
        let content = try Repo.content()
        for x in [37.5, 42.5] {
            var sim = night(content)
            sim.visitor = .init(x: x, y: 56.5)
            XCTAssertEqual(sim.classify(sim.light(at: sim.visitor!)), .lit)
            sim.step()
            XCTAssertNil(sim.visitor)
            XCTAssertFalse(sim.lamps.contains(where: \.snuffed))
        }
    }
    func testWatchedFreezesAndSnuffsNothing() throws {
        let content = try Repo.content()
        var sim = night(content)
        sim.player = .init(x: 41.5, y: 56.5)
        let foot = TilePosition(x: 41.5, y: 51.5)
        sim.visitor = foot
        advance(&sim, 18, .init(aim: .pi / 2))
        XCTAssertTrue(sim.visitorWatched)
        XCTAssertEqual(sim.visitor, foot)
        XCTAssertFalse(sim.lamps.contains(where: \.severed))
    }
    func testWatchingRequiresVisibleFootTile() throws {
        let content = try Repo.content()
        var sim = night(content)
        sim.player = .init(x: 43.5, y: 10.5)
        sim.visitor = .init(x: 48.5, y: 10.5)
        sim.step(.init(aim: 0))
        XCTAssertGreaterThan(sim.coneAmount(at: sim.visitor!), 0.02)
        XCTAssertFalse(sim.visitorWatched, "The authored rock wall occludes the foot")
    }
    func testHoldThresholdsFromContent() throws {
        let content = try Repo.content()
        let hold = content.events.hold
        var sim = night(content)
        sim.player = .init(x: 50.5, y: 48.5)
        advance(&sim, hold.telegraphSec - 0.05)
        XCTAssertFalse(sim.holdTelegraph)
        sim.step()
        XCTAssertTrue(sim.holdTelegraph)
        advance(&sim, hold.toHurtSec - hold.telegraphSec - 0.05)
        XCTAssertEqual(sim.health, .fine)
        sim.step()
        XCTAssertEqual(sim.health, .hurt)
        advance(&sim, hold.toBleedingSec - 0.05)
        XCTAssertEqual(sim.health, .hurt)
        sim.step()
        XCTAssertEqual(sim.health, .bleeding)
        advance(&sim, hold.toDownSec - 0.05)
        XCTAssertEqual(sim.health, .bleeding)
        sim.step()
        XCTAssertEqual(sim.health, .down)
    }
    func testHoldResetsOnSafeGroundAndInsideProtects() throws {
        let content = try Repo.content()
        let hold = content.events.hold
        var sim = night(content)
        sim.player = .init(x: 50.5, y: 48.5)
        advance(&sim, hold.toHurtSec - 0.05)
        sim.player = .init(x: 34.5, y: 56.5) // lamp edge: Dim
        XCTAssertEqual(sim.playerLight, .dim)
        advance(&sim, hold.resetSec)
        XCTAssertFalse(sim.holdTelegraph)
        sim.player = .init(x: 50.5, y: 48.5)
        advance(&sim, hold.toHurtSec - 0.05)
        XCTAssertEqual(sim.health, .fine)
        sim.inside = true
        advance(&sim, hold.toHurtSec)
        XCTAssertEqual(sim.health, .fine)
    }
    func testReachOnlyOnDimAndDark() throws {
        let content = try Repo.content()
        for (player, visitor, expectedLight) in [
            (TilePosition(x: 38.5, y: 56.5), TilePosition(x: 37.5, y: 56.5), DarkSlice.Light.lit),
            (TilePosition(x: 34.5, y: 56.5), TilePosition(x: 33.5, y: 56.5), .dim),
            (TilePosition(x: 50.5, y: 48.5), TilePosition(x: 51.5, y: 48.5), .dark)
        ] {
            var sim = night(content)
            sim.player = player; sim.visitor = visitor
            XCTAssertEqual(sim.playerLight, expectedLight)
            sim.step()
            XCTAssertEqual(sim.health == .down, expectedLight != .lit)
        }
    }
    func testSpawnTimeoutDawnAndThreeNights() throws {
        let content = try Repo.content()
        var sim = DarkSlice(content: content)
        advance(&sim, sim.clock.start(of: .night)!)
        let spawn = try XCTUnwrap(sim.visitor)
        XCTAssertEqual(sim.classify(sim.light(at: spawn)), .dark)
        XCTAssertEqual(sim.coneAmount(at: spawn), 0)
        XCTAssertLessThanOrEqual(hypot(spawn.x - sim.player.x, spawn.y - sim.player.y), 8)
        sim.player = sim.relay!.position
        sim.visitor = nil
        advance(&sim, content.events.darkSlice.relay.repairSec, .init(repair: true))
        sim.player = .init(x: 41.5, y: 56.5)
        sim.visitor = .init(x: 41.5, y: 51.5)
        let timeout = content.events.events.first { $0.id == "visitor" }!.act.timeoutSec!
        advance(&sim, timeout, .init(aim: .pi / 2))
        XCTAssertNil(sim.visitor)
        let endTick = UInt64((2 * sim.clock.cycleLength + sim.clock.start(of: .dawn)!) * 20)
        while sim.tick < endTick && sim.outcome == .playing {
            let player = sim.player
            sim.visitor = nil
            if let relay = sim.relay, relay.broken { sim.player = relay.position }
            sim.step(.init(repair: true))
            sim.player = player
        }
        XCTAssertEqual(sim.outcome, .survived)
        XCTAssertEqual(sim.downs, 0)
        XCTAssertEqual(sim.cyclePosition.cycle, 3)
        XCTAssertEqual(sim.cyclePosition.phase, .dawn)
        let player = sim.player
        sim.step(.init(walkX: 1))
        XCTAssertEqual(sim.tick, endTick)
        XCTAssertEqual(sim.player, player)
    }
    func testDownWaitsFullTwentySecondsThenWakesAndCanWalk() throws {
        let content = try Repo.content()
        var sim = night(content)
        sim.player = .init(x: 50.5, y: 48.5)
        sim.visitor = .init(x: 51.5, y: 48.5)
        sim.step()
        XCTAssertEqual(sim.health, .down)
        XCTAssertEqual(sim.downCause, .taken)
        XCTAssertEqual(sim.downRemainingSec, 20)
        let downPosition = sim.player
        advance(&sim, 19.95, .init(walkX: 1, repair: true))
        XCTAssertEqual(sim.player, downPosition)
        XCTAssertEqual(sim.health, .down)
        XCTAssertEqual(sim.downRemainingSec, 0.05, accuracy: 0.001)
        sim.step()
        XCTAssertEqual(sim.health, .hurt)
        XCTAssertEqual(sim.player, DarkSlice.lampLineStart)
        XCTAssertEqual(sim.downRemainingSec, 0)
        XCTAssertFalse(sim.holdTelegraph)
        XCTAssertFalse(sim.lamps[0].severed)
        XCTAssertTrue(sim.captions.contains { $0.text == "You wake at the lamp line" })
        sim.step(.init(walkX: 1))
        XCTAssertGreaterThan(sim.player.x, DarkSlice.lampLineStart.x)
    }
    func testThirdDownLosesAndFreezesRun() throws {
        let content = try Repo.content()
        var sim = night(content)
        for down in 1...DarkSlice.downsToLose {
            sim.player = .init(x: 50.5, y: 48.5)
            sim.visitor = .init(x: 51.5, y: 48.5)
            sim.step()
            XCTAssertEqual(sim.downs, down)
            if down < DarkSlice.downsToLose {
                XCTAssertEqual(sim.outcome, .playing)
                advance(&sim, sim.downWakeAfterSec)
                XCTAssertEqual(sim.health, .hurt)
            }
        }
        XCTAssertEqual(sim.outcome, .lost)
        XCTAssertEqual(sim.downRemainingSec, 0)
        let endTick = sim.tick, player = sim.player
        advance(&sim, 30, .init(walkX: 1))
        XCTAssertEqual(sim.tick, endTick)
        XCTAssertEqual(sim.player, player)
        let restarted = DarkSlice(content: content)
        XCTAssertEqual(restarted.outcome, .playing)
        XCTAssertEqual(restarted.downs, 0)
        XCTAssertEqual(restarted.health, .fine)
    }
    func testVisitorCreepsEachTickAndRoutesThroughHoldDoorway() throws {
        let content = try Repo.content()
        var sim = night(content)
        sim.inside = true
        sim.player = .init(x: 50.5, y: 61.5)
        for i in sim.lamps.indices { sim.sever(i) }
        sim.visitor = .init(x: 46.5, y: 65.5)
        let start = sim.visitor!
        sim.step(.init(aim: .pi / 2))
        let next = try XCTUnwrap(sim.visitor)
        XCTAssertGreaterThan(hypot(next.x - start.x, next.y - start.y), 0)
        XCTAssertLessThan(hypot(next.x - start.x, next.y - start.y), 0.1)
        for _ in 0..<500 {
            sim.step(.init(aim: .pi / 2))
            if let v = sim.visitor { XCTAssertTrue(sim.grid.isWalkable(x: Int(v.x), y: Int(v.y))) }
            if sim.health == .down { break }
        }
        XCTAssertEqual(sim.health, .down, "Visitor should reach the player through the doorway")
    }
    func testSameTickInputsReplayExactly() throws {
        let content = try Repo.content()
        var a = DarkSlice(content: content), b = a
        for tick in 0..<3000 {
            let input = DarkSlice.Input(walkX: tick % 200 < 100 ? 0.1 : -0.1, aim: Double(tick) / 100, repair: tick % 50 < 40)
            a.step(input); b.step(input)
            XCTAssertEqual(a.player, b.player)
            XCTAssertEqual(a.visitor, b.visitor)
            XCTAssertEqual(a.lamps, b.lamps)
            XCTAssertEqual(a.health, b.health)
            XCTAssertEqual(a.outcome, b.outcome)
            XCTAssertEqual(a.downRemainingSec, b.downRemainingSec)
            XCTAssertEqual(a.captions, b.captions)
            XCTAssertEqual(a.soundEvents, b.soundEvents)
        }
    }
}
