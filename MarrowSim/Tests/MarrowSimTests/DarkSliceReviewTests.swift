import XCTest
@testable import MarrowSim

final class DarkSliceReviewTests: XCTestCase {
    private func advance(_ sim: inout DarkSlice, seconds: Double, input: DarkSlice.Input = .init()) {
        for _ in 0..<Int((seconds * 20).rounded()) { sim.step(input) }
    }

    /// Set up a phase boundary without an earlier encounter changing the test's lamp line.
    private func advanceQuietly(_ sim: inout DarkSlice, to tick: UInt64) {
        for _ in sim.tick..<tick {
            sim.visitor = nil
            sim.step()
        }
        sim.visitor = nil
        XCTAssertEqual(sim.tick, tick)
    }

    func testEveryStationTileCanSpawnAReachableVisitorInEightDirections() throws {
        let content = try Repo.content()
        var before = DarkSlice(content: content)
        advanceQuietly(&before, to: UInt64(before.clock.start(of: .night)! * 20) - 1)
        for y in 0..<before.grid.height {
            for x in 0..<before.grid.width where before.grid.isWalkable(x: x, y: y) && before.ground(x: x, y: y) != nil {
                for direction in 0..<8 {
                    let aim = Double(direction) * .pi / 4
                    var sim = before
                    sim.player = .init(x: Double(x) + 0.5, y: Double(y) + 0.5)
                    sim.step(.init(aim: aim))
                    let visitor = try XCTUnwrap(sim.visitor, "No spawn at \(x),\(y), aim \(aim)")
                    let vx = Int(visitor.x), vy = Int(visitor.y)
                    XCTAssertNotNil(sim.ground(x: vx, y: vy), "Spawn escaped the sealed station")
                    XCTAssertTrue(sim.grid.isWalkable(x: vx, y: vy))
                    XCTAssertTrue(sim.field.hasLineOfSight(fromX: x, fromY: y, toX: vx, toY: vy),
                                  "Spawn behind a wall at \(x),\(y), aim \(aim)")
                    XCTAssertEqual(sim.classify(sim.light(at: visitor)), .dark)
                    XCTAssertEqual(sim.coneAmount(at: visitor), 0)
                    XCTAssertGreaterThanOrEqual(hypot(visitor.x - sim.player.x, visitor.y - sim.player.y), 2)
                }
            }
        }
    }

    func testSpawnNearRoomCornersWithOffCenterPlayerFeet() throws {
        let content = try Repo.content()
        var before = DarkSlice(content: content)
        advanceQuietly(&before, to: UInt64(before.clock.start(of: .night)! * 20) - 1)
        for tile in [TilePoint(x: 28, y: 53), .init(x: 72, y: 59), .init(x: 40, y: 48),
                     .init(x: 52, y: 48), .init(x: 45, y: 69), .init(x: 55, y: 69),
                     .init(x: 49, y: 63), .init(x: 51, y: 63)] {
            for offset in [0.01, 0.99] {
                for direction in 0..<16 {
                    var sim = before
                    sim.player = .init(x: Double(tile.x) + offset, y: Double(tile.y) + offset)
                    sim.step(.init(aim: Double(direction) * .pi / 8))
                    let visitor = try XCTUnwrap(sim.visitor, "No spawn near \(tile), offset \(offset), direction \(direction)")
                    XCTAssertTrue(sim.grid.isWalkable(x: Int(visitor.x), y: Int(visitor.y)))
                    XCTAssertTrue(sim.field.hasLineOfSight(fromX: tile.x, fromY: tile.y,
                                                          toX: Int(visitor.x), toY: Int(visitor.y)))
                    XCTAssertEqual(sim.coneAmount(at: visitor), 0)
                    XCTAssertGreaterThanOrEqual(hypot(visitor.x - sim.player.x, visitor.y - sim.player.y), 2)
                }
            }
        }
    }

    func testLookingForTheSpawnRevealsAndFreezesItBeforeItReachesThePlayer() throws {
        let content = try Repo.content()
        for start in [TilePosition(x: 28.5, y: 53.5), .init(x: 50.5, y: 66.5),
                      .init(x: 72.5, y: 59.5), .init(x: 46.5, y: 48.5), DarkSlice.lampLineStart] {
            var sim = DarkSlice(content: content)
            advanceQuietly(&sim, to: UInt64(sim.clock.start(of: .night)! * 20) - 1)
            sim.player = start
            sim.step()
            for _ in 0..<120 {
                let visitor = try XCTUnwrap(sim.visitor)
                let aim = atan2(sim.player.y - floor(visitor.y) - 0.5, floor(visitor.x) + 0.5 - sim.player.x)
                sim.step(.init(aim: aim))
                if sim.visitorWatched { break }
            }
            XCTAssertTrue(sim.visitorWatched, "Looking from \(start) never found the Visitor")
            XCTAssertNotEqual(sim.health, .down)
            let visitor = try XCTUnwrap(sim.visitor)
            for (width, height) in [(content.ui.frameWidth, content.ui.frameHeight)] {
                let tile = content.ui.camera.tilePt
                let player = TilePosition(x: sim.player.x * tile, y: -sim.player.y * tile)
                let camera = SlicePresentation.WalkCamera(player: player, zoom: content.ui.camera.walkZoom.night,
                                                          width: width, height: height)
                XCTAssertEqual(camera.center, player)
                XCTAssertEqual(camera.screenPoint(player), .init(x: 0, y: 0))
                let foot = camera.screenPoint(.init(x: visitor.x * tile, y: -visitor.y * tile))
                let scale = SlicePresentation.actorScale / camera.scale
                let screen = CGRect(x: -width / 2, y: -height / 2, width: width, height: height)
                XCTAssertTrue(screen.contains(CGPoint(x: foot.x, y: foot.y)), "Watched Visitor feet must be on screen")
                let body = CGRect(x: foot.x - 13.5 * scale, y: foot.y, width: 27 * scale, height: 65 * scale)
                let visibleBody = screen.intersection(body)
                XCTAssertGreaterThanOrEqual(visibleBody.width, 20)
                XCTAssertGreaterThanOrEqual(visibleBody.height, 15, "A watched Visitor must have a readable body; head clipping is allowed")
            }
            advance(&sim, seconds: 2, input: .init(aim: sim.aim))
            XCTAssertEqual(sim.visitor, visitor)
        }
    }

    func testHoldDownWakesAcrossDawnWithSafeWalkableLampAndNoHeldActions() throws {
        let content = try Repo.content()
        let hold = content.events.hold
        let exposure = hold.toHurtSec + hold.toBleedingSec + hold.toDownSec
        var sim = DarkSlice(content: content)
        advanceQuietly(&sim, to: UInt64((sim.clock.start(of: .dawn)! - exposure - 1) * 20))
        sim.player = .init(x: 50.5, y: 66.5)
        advance(&sim, seconds: exposure)
        XCTAssertEqual(sim.health, .down)
        XCTAssertEqual(sim.downCause, .down)
        XCTAssertEqual(sim.downs, 1)
        XCTAssertEqual(sim.downRemainingSec, sim.downWakeAfterSec)
        for i in sim.lamps.indices { sim.sever(i, snuffed: true) }
        let downAt = sim.player
        advance(&sim, seconds: sim.downWakeAfterSec - 0.05, input: .init(walkX: 1, repair: true))
        XCTAssertEqual(sim.health, .down)
        XCTAssertEqual(sim.player, downAt)
        XCTAssertEqual(sim.downRemainingSec, 0.05, accuracy: 1e-9)
        sim.step(.init(walkX: 1, repair: true))
        XCTAssertEqual(sim.health, .hurt)
        XCTAssertNil(sim.downCause)
        XCTAssertEqual(sim.downs, 1)
        XCTAssertEqual(sim.downRemainingSec, 0)
        XCTAssertFalse(sim.holdTelegraph)
        XCTAssertEqual(sim.player, DarkSlice.lampLineStart)
        XCTAssertTrue(sim.grid.isWalkable(x: Int(sim.player.x), y: Int(sim.player.y)))
        XCTAssertEqual(sim.playerLight, .lit)
        XCTAssertFalse(sim.lamps[0].severed)
        XCTAssertFalse(sim.lamps[0].snuffed)
        XCTAssertTrue(sim.lamps.dropFirst().allSatisfy(\.severed))
        sim.step(.init(walkX: 1))
        XCTAssertGreaterThan(sim.player.x, DarkSlice.lampLineStart.x)
    }

    func testFinalDawnWhileDownEndsCountdownAndFreezesTheRun() throws {
        let content = try Repo.content()
        var sim = DarkSlice(content: content)
        let endTick = UInt64((2 * sim.clock.cycleLength + sim.clock.start(of: .dawn)!) * 20)
        advanceQuietly(&sim, to: endTick - 2)
        sim.player = .init(x: 50.5, y: 66.5)
        sim.visitor = .init(x: 51.5, y: 66.5)
        sim.step()
        XCTAssertEqual(sim.health, .down)
        XCTAssertEqual(sim.downRemainingSec, 20)
        sim.step()
        XCTAssertEqual(sim.outcome, .survived)
        XCTAssertEqual(sim.downRemainingSec, 0, "A terminal run must not advertise a wake that cannot happen")
        XCTAssertNil(sim.visitor)
        let player = sim.player, lamps = sim.lamps
        advance(&sim, seconds: 30, input: .init(walkX: 1, aim: 1, repair: true))
        XCTAssertEqual(sim.tick, endTick)
        XCTAssertEqual(sim.player, player)
        XCTAssertEqual(sim.lamps, lamps)
        XCTAssertEqual(sim.outcome, .survived)
        XCTAssertEqual(sim.downRemainingSec, 0)
    }

    func testRestartAfterEitherEndingReplaysLikeAFreshRun() throws {
        let content = try Repo.content()
        for lose in [false, true] {
            var sim = DarkSlice(content: content)
            if lose {
                advanceQuietly(&sim, to: UInt64(sim.clock.start(of: .night)! * 20))
                for down in 1...DarkSlice.downsToLose {
                    sim.player = .init(x: 50.5, y: 66.5)
                    sim.visitor = .init(x: 51.5, y: 66.5)
                    sim.step()
                    if down < DarkSlice.downsToLose { advance(&sim, seconds: sim.downWakeAfterSec) }
                }
                XCTAssertEqual(sim.outcome, .lost)
            } else {
                advanceQuietly(&sim, to: UInt64((2 * sim.clock.cycleLength + sim.clock.start(of: .dawn)!) * 20))
                XCTAssertEqual(sim.outcome, .survived)
            }
            sim.remember(x: 50, y: 66)
            sim.inside = true
            for i in sim.lamps.indices { sim.sever(i, snuffed: true) }
            // This is the same reconstruction used by the scene's restart action.
            sim = DarkSlice(content: content)
            var fresh = DarkSlice(content: content)
            XCTAssertEqual(sim.tick, 0)
            XCTAssertEqual(sim.downs, 0)
            XCTAssertEqual(sim.health, .fine)
            XCTAssertEqual(sim.outcome, .playing)
            XCTAssertNil(sim.downCause)
            XCTAssertNil(sim.visitor)
            XCTAssertFalse(sim.inside)
            XCTAssertFalse(sim.holdTelegraph)
            XCTAssertEqual(sim.downRemainingSec, 0)
            XCTAssertEqual(sim.field, fresh.field, "Memory and occlusion must reset together")
            XCTAssertEqual(sim.lamps, fresh.lamps)
            for tick in 0..<3000 {
                let input = DarkSlice.Input(walkX: tick % 400 < 200 ? 0.3 : -0.3,
                                            aim: Double(tick) / 50, repair: tick % 80 < 50)
                sim.step(input); fresh.step(input)
                XCTAssertEqual(sim.player, fresh.player)
                XCTAssertEqual(sim.visitor, fresh.visitor)
                XCTAssertEqual(sim.health, fresh.health)
                XCTAssertEqual(sim.lamps, fresh.lamps)
                XCTAssertEqual(sim.captions, fresh.captions)
                XCTAssertEqual(sim.outcome, fresh.outcome)
                XCTAssertEqual(sim.downRemainingSec, fresh.downRemainingSec)
            }
        }
    }

    func testStationRoomsHoldAndLampsAreConnectedAndWallsMatchVision() throws {
        let content = try Repo.content()
        let sim = DarkSlice(content: content)
        let original = TileGrid(content: content)
        let start = TilePoint(x: Int(sim.player.x), y: Int(sim.player.y))
        var reached: Set<TilePoint> = [start]
        var queue = [start], head = 0
        while head < queue.count {
            let p = queue[head]; head += 1
            for (dx, dy) in [(1, 0), (0, 1), (-1, 0), (0, -1)] {
                let next = TilePoint(x: p.x + dx, y: p.y + dy)
                if sim.grid.isWalkable(x: next.x, y: next.y), reached.insert(next).inserted { queue.append(next) }
            }
        }
        for y in 0..<sim.grid.height {
            for x in 0..<sim.grid.width {
                let ground = sim.ground(x: x, y: y)
                XCTAssertEqual(sim.field.isBlocked(x: x, y: y), !sim.grid.isWalkable(x: x, y: y))
                if let ground {
                    XCTAssertEqual(sim.grid.isWalkable(x: x, y: y), ground != .wall)
                    if ground != .wall { XCTAssertTrue(reached.contains(.init(x: x, y: y))) }
                } else {
                    XCTAssertEqual(sim.grid.terrain(x: x, y: y), original.terrain(x: x, y: y))
                    XCTAssertFalse(reached.contains(.init(x: x, y: y)), "The station shell should enclose the rooms")
                }
            }
        }
        for lamp in sim.lamps {
            XCTAssertEqual(sim.ground(x: lamp.x, y: lamp.y), .plating)
            XCTAssertTrue(reached.contains(.init(x: lamp.x, y: lamp.y)))
        }
        XCTAssertEqual(sim.ground(x: 46, y: 49), .plating, "HAB sign")
        XCTAssertEqual(sim.ground(x: 43, y: 58), .plating, "Lamp line sign")
        XCTAssertEqual(sim.ground(x: 50, y: 61), .plating, "Hold entrance sign")
        XCTAssertEqual(sim.ground(x: 50, y: 66), .hold, "Hold floor sign")
        for x in 45...55 {
            XCTAssertEqual(sim.ground(x: x, y: 63), (49...51).contains(x) ? .plating : .wall)
        }
    }
}
