import XCTest
@testable import MarrowSim

final class DarkSliceRelayTests: XCTestCase {
    private func advance(_ sim: inout DarkSlice, to tick: UInt64) {
        while sim.tick < tick && sim.outcome == .playing {
            sim.visitor = nil
            sim.step()
        }
    }

    private func night(_ content: Content) -> DarkSlice {
        var sim = DarkSlice(content: content)
        advance(&sim, to: UInt64(sim.clock.start(of: .night)! * 20))
        sim.visitor = nil
        return sim
    }

    private func repair(_ sim: inout DarkSlice, ticks: Int) {
        for _ in 0..<ticks { sim.visitor = nil; sim.step(.init(repair: true)) }
    }

    func testBreaksEveryNightOnDarkReachableTileFarFromFullLampLine() throws {
        let content = try Repo.content()
        var sim = DarkSlice(content: content)
        var positions: [TilePosition] = []
        for night in 1...3 {
            advance(&sim, to: UInt64((Double(night - 1) * sim.clock.cycleLength + sim.clock.start(of: .night)!) * 20))
            let relay = try XCTUnwrap(sim.relay)
            XCTAssertTrue(relay.broken)
            XCTAssertTrue(sim.captions.contains { $0.text == "relay down" && ($0.dx != 0 || $0.dy != 0) })
            XCTAssertTrue(sim.soundEvents.contains(.relayBroken(dx: relay.position.x - sim.player.x, dy: relay.position.y - sim.player.y)))
            XCTAssertTrue(sim.grid.isWalkable(x: Int(relay.position.x), y: Int(relay.position.y)))
            XCTAssertEqual(sim.classify(sim.light(at: relay.position)), .dark)
            XCTAssertEqual(sim.lightSources.count, sim.lamps.count, "Relay must never emit light")
            // Independently flood outward from the beacon to find the nearest lamp footprint.
            let start = TilePoint(x: Int(relay.position.x), y: Int(relay.position.y))
            var seen: Set<TilePoint> = [start], queue = [(start, 0)], head = 0
            var nearestLight: Int?
            while head < queue.count {
                let (p, distance) = queue[head]; head += 1
                if sim.classify(sim.light(at: .init(x: Double(p.x) + 0.5, y: Double(p.y) + 0.5))) != .dark {
                    nearestLight = distance; break
                }
                for (dx, dy) in [(1, 0), (0, 1), (-1, 0), (0, -1)] {
                    let next = TilePoint(x: p.x + dx, y: p.y + dy)
                    if sim.grid.isWalkable(x: next.x, y: next.y), seen.insert(next).inserted { queue.append((next, distance + 1)) }
                }
            }
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(nearestLight), content.events.darkSlice.relay.minDistanceFromLightTiles)
            positions.append(relay.position)
            sim.player = relay.position
            repair(&sim, ticks: Int(content.events.darkSlice.relay.repairSec * 20))
            XCTAssertFalse(sim.relay!.broken)
            sim.player = DarkSlice.lampLineStart
        }
        XCTAssertNotEqual(positions[0], positions[1])
        XCTAssertNotEqual(positions[1], positions[2])
    }

    func testContinuousRepairUsesDataDurationAndEmitsChime() throws {
        let content = try Repo.content()
        var sim = night(content)
        sim.player = sim.relay!.position
        let sources = sim.lightSources
        let duration = Int(content.events.darkSlice.relay.repairSec * 20)
        repair(&sim, ticks: duration - 1)
        XCTAssertTrue(sim.relay!.broken)
        sim.step(.init(repair: true))
        XCTAssertFalse(sim.relay!.broken)
        XCTAssertTrue(sim.captions.contains { $0.text == "relay fixed" })
        XCTAssertTrue(sim.soundEvents.contains(.relayFixed(dx: 0, dy: 0)))
        XCTAssertTrue(sim.soundEvents.contains(.repairStopped))
        XCTAssertEqual(sim.lightSources, sources)
    }

    func testMovingAwayOrReleasingResetsRepair() throws {
        let content = try Repo.content()
        for release in [false, true] {
            var sim = night(content)
            let position = sim.relay!.position
            sim.player = position
            let duration = Int(content.events.darkSlice.relay.repairSec * 20)
            repair(&sim, ticks: duration - 1)
            if !release { sim.player = DarkSlice.lampLineStart }
            sim.step(.init(repair: !release))
            XCTAssertTrue(sim.soundEvents.contains(.repairStopped))
            sim.player = position
            repair(&sim, ticks: duration - 1)
            XCTAssertTrue(sim.relay!.broken)
            sim.step(.init(repair: true))
            XCTAssertFalse(sim.relay!.broken)
        }
    }

    func testLampAndRelayRepairNeverShareProgress() throws {
        let content = try Repo.content()
        var sim = night(content)
        let position = sim.relay!.position
        // Put a severed lamp on the relay tile to exercise explicit target priority.
        sim.lamps = [.init(x: Int(position.x), y: Int(position.y))]
        sim.sever(0)
        sim.player = position
        let duration = Int(content.events.darkSlice.relay.repairSec * 20)
        repair(&sim, ticks: duration)
        XCTAssertFalse(sim.relay!.broken)
        XCTAssertTrue(sim.lamps[0].severed)
        let lampTicks = Int(content.buildings.building("lamp")!.repair!.sec * 20)
        repair(&sim, ticks: lampTicks - 1)
        XCTAssertTrue(sim.lamps[0].severed)
        sim.step(.init(repair: true))
        XCTAssertFalse(sim.lamps[0].severed)
    }

    func testUnfixedDawnAddsExactlyOneDownWithoutKnockoutOrTeleport() throws {
        let content = try Repo.content()
        var sim = night(content)
        let player = sim.player, health = sim.health
        let dawn = UInt64(sim.clock.start(of: .dawn)! * 20)
        advance(&sim, to: dawn)
        XCTAssertEqual(sim.downs, 1)
        XCTAssertEqual(sim.player, player)
        XCTAssertEqual(sim.health, health)
        XCTAssertNil(sim.downCause)
        XCTAssertEqual(sim.downRemainingSec, 0)
        XCTAssertTrue(sim.captions.contains { $0.text == "Relay lost" })
        advance(&sim, to: dawn + 100)
        XCTAssertEqual(sim.downs, 1)
    }

    func testFixedDawnAddsNoDown() throws {
        let content = try Repo.content()
        var sim = night(content)
        sim.player = sim.relay!.position
        repair(&sim, ticks: Int(content.events.darkSlice.relay.repairSec * 20))
        sim.player = DarkSlice.lampLineStart
        advance(&sim, to: UInt64(sim.clock.start(of: .dawn)! * 20) + 100)
        XCTAssertEqual(sim.downs, 0)
    }

    func testThreeMissedRelaysLoseAtFinalDawnAndTerminalRunSkipsPenalty() throws {
        let content = try Repo.content()
        var a = DarkSlice(content: content), b = a
        let end = UInt64((2 * a.clock.cycleLength + a.clock.start(of: .dawn)!) * 20)
        for _ in 0..<end {
            a.visitor = nil; b.visitor = nil
            a.step(); b.step()
            XCTAssertEqual(a.relay, b.relay)
            XCTAssertEqual(a.downs, b.downs)
            XCTAssertEqual(a.captions, b.captions)
            XCTAssertEqual(a.soundEvents, b.soundEvents)
        }
        XCTAssertEqual(a.downs, 3)
        XCTAssertEqual(a.outcome, .lost)
        XCTAssertEqual(a.health, .fine)
        let tick = a.tick
        for _ in 0..<100 { a.step() }
        XCTAssertEqual(a.tick, tick)
        XCTAssertEqual(a.downs, 3)
    }
}
