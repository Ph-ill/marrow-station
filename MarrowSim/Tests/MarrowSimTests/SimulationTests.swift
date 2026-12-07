import Foundation
import XCTest
@testable import MarrowSim

final class SimRNGTests: XCTestCase {
    func testSplitMix64ReferenceVectors() {
        var rng = SimRNG(seed: 0)
        XCTAssertEqual(rng.next(), 0xE220_A839_7B1D_CDAF)
        XCTAssertEqual(rng.next(), 0x6E78_9E6A_A1B9_65F4)
        XCTAssertEqual(rng.next(), 0x06C4_5D18_8009_454F)
    }

    func testUnitAndIndexRanges() {
        var rng = SimRNG(seed: 42)
        for _ in 0..<10_000 {
            let unit = rng.nextUnit()
            XCTAssertTrue(unit >= 0 && unit < 1)
            XCTAssertTrue((0..<7).contains(rng.nextIndex(below: 7)))
        }
    }
}

final class SimulationTests: XCTestCase {
    private var content: Content!

    override func setUpWithError() throws {
        content = try Repo.content()
    }

    /// A scripted command log: walk east, then north-west, then stop.
    private func run(seed: UInt64, ticks: Int) -> Simulation {
        var sim = Simulation(content: content, seed: seed)
        for t in 0..<ticks {
            switch t {
            case 0: sim.step([.walk(dx: 1, dy: 0)])
            case 100: sim.step([.walk(dx: -0.7, dy: -0.7)])
            case 250: sim.step([.walk(dx: 0, dy: 0)])
            default: sim.step()
            }
        }
        return sim
    }

    func testSameSeedAndCommandsReplayExactly() {
        let a = run(seed: 1337, ticks: 2_000)
        let b = run(seed: 1337, ticks: 2_000)
        XCTAssertEqual(a.stateHash, b.stateHash)
        XCTAssertEqual(a.player, b.player)
        XCTAssertEqual(a.signs, b.signs)
    }

    func testDifferentSeedsDiverge() {
        XCTAssertNotEqual(run(seed: 1, ticks: 200).stateHash, run(seed: 2, ticks: 200).stateHash)
    }

    func testPlayerStartsOnHabDoorAndWalksAtWalkSpeed() {
        var sim = Simulation(content: content, seed: 7)
        let door = content.map.anchors.hab.door
        XCTAssertEqual(sim.player, TilePosition(x: Double(door.x) + 0.5, y: Double(door.y) + 0.5))
        let start = sim.player
        sim.step([.walk(dx: 1, dy: 0)])
        for _ in 1..<Simulation.ticksPerSecond { sim.step() }
        XCTAssertEqual(sim.player.x - start.x, content.simProfiles.sim.walkTilesPerSec, accuracy: 1e-9)
        XCTAssertEqual(sim.player.y, start.y)
    }

    func testWalkIntentIsClampedToUnitSpeed() {
        var sim = Simulation(content: content, seed: 7)
        let start = sim.player
        sim.step([.walk(dx: 30, dy: 40)])
        let moved = ((sim.player.x - start.x) * (sim.player.x - start.x) + (sim.player.y - start.y) * (sim.player.y - start.y)).squareRoot()
        XCTAssertEqual(moved, content.simProfiles.sim.walkTilesPerSec / Double(Simulation.ticksPerSecond), accuracy: 1e-9)
    }

    func testImpassableBorderBlocksWalking() {
        var sim = Simulation(content: content, seed: 7)
        sim.step([.walk(dx: 0, dy: 1)])
        for _ in 0..<(Simulation.ticksPerSecond * 30) { sim.step() }
        // border_s covers y >= 88, so the player stops inside the last walkable row.
        XCTAssertLessThan(sim.player.y, 88)
        XCTAssertGreaterThan(sim.player.y, 87)
        XCTAssertTrue(sim.grid.isWalkable(x: Int(sim.player.x), y: Int(sim.player.y)))
    }

    func testPreviousPlayerSupportsInterpolation() {
        var sim = Simulation(content: content, seed: 7)
        sim.step([.walk(dx: 1, dy: 0)])
        let before = sim.player
        sim.step()
        XCTAssertEqual(sim.previousPlayer, before)
        XCTAssertGreaterThan(sim.player.x, before.x)
    }

    func testPlanetSignsUpdateAtOneHertzFromTheSeededRNG() {
        var sim = Simulation(content: content, seed: 99)
        XCTAssertNil(sim.signs.intrusion)
        XCTAssertEqual(sim.signs.heartbeat, .slow)
        for _ in 0..<(Simulation.ticksPerSecond - 1) { sim.step() }
        XCTAssertNil(sim.signs.intrusion)
        sim.step()
        let line = try? XCTUnwrap(sim.signs.intrusion)
        XCTAssertTrue(content.text.intrusion.dormant.contains(line ?? ""))
    }
}

final class AttentionTests: XCTestCase {
    func testTierThresholdsAndClamp() throws {
        var attention = Attention(content: try Repo.content())
        XCTAssertEqual(attention.tier, .dormant)
        XCTAssertEqual(attention.tier(for: 24.99), .dormant)
        XCTAssertEqual(attention.tier(for: 25), .stirring)
        XCTAssertEqual(attention.tier(for: 50), .restless)
        XCTAssertEqual(attention.tier(for: 75), .roused)
        attention.add(250)
        XCTAssertEqual(attention.value, 100)
        attention.add(-500)
        XCTAssertEqual(attention.value, 0)
    }

    func testSignsFollowTierWithoutExposingIt() {
        XCTAssertEqual(PlanetSigns(tier: .dormant, intrusion: nil).heartbeat, .slow)
        XCTAssertEqual(PlanetSigns(tier: .roused, intrusion: nil).heartbeat, .pounding)
        XCTAssertLessThan(PlanetSigns(tier: .stirring, intrusion: nil).heartbeat, PlanetSigns(tier: .restless, intrusion: nil).heartbeat)
    }
}

final class FixedStepperTests: XCTestCase {
    func testAccumulatesWholeTicks() {
        var stepper = FixedStepper(ticksPerSecond: 20, maxTicksPerFrame: 4)
        XCTAssertEqual(stepper.advance(by: 1.0 / 60), 0)
        XCTAssertEqual(stepper.advance(by: 1.0 / 60), 0)
        XCTAssertEqual(stepper.advance(by: 1.0 / 60), 1)
        var total = 0
        for _ in 0..<600 { total += stepper.advance(by: 1.0 / 60) }
        XCTAssertEqual(total, 200, "10 s at 60 fps is 200 ticks at 20 Hz")
    }

    func testCatchUpIsCappedAndExcessDropped() {
        var stepper = FixedStepper(ticksPerSecond: 20, maxTicksPerFrame: 4)
        XCTAssertEqual(stepper.advance(by: 5), 4)
        XCTAssertLessThan(stepper.interpolation, 1)
        XCTAssertEqual(stepper.advance(by: 0.0001), 0)
    }

    func testIgnoresInvalidFrameTimes() {
        var stepper = FixedStepper()
        XCTAssertEqual(stepper.advance(by: -1), 0)
        XCTAssertEqual(stepper.advance(by: .nan), 0)
        XCTAssertEqual(stepper.advance(by: .infinity), 0)
    }
}

final class TileGridTests: XCTestCase {
    func testFeaturesAndTerrainFromMap() throws {
        let content = try Repo.content()
        let grid = TileGrid(content: content)
        XCTAssertEqual(grid.terrain(x: 0, y: 0), .impassable)
        XCTAssertEqual(grid.terrain(x: 12, y: 4), .rock)
        XCTAssertEqual(grid.feature(x: 44, y: 52), .hab)
        XCTAssertEqual(grid.feature(x: 47, y: 55), .hab)
        XCTAssertEqual(grid.feature(x: 36, y: 58), .ferriteOre)
        XCTAssertEqual(grid.feature(x: 37, y: 59), .ferriteOre, "a spot covers the 2x2 drill footprint")
        XCTAssertEqual(grid.feature(x: 32, y: 27), .calcite)
        XCTAssertEqual(grid.feature(x: 30, y: 53), .tallow)
        XCTAssertEqual(grid.feature(x: 54, y: 52), .hatch)
        XCTAssertEqual(grid.feature(x: 66, y: 26), .hatch)
        XCTAssertEqual(grid.feature(x: 83, y: 53), .gland)
        XCTAssertEqual(grid.zone(x: 10, y: 10), "ribs")
        XCTAssertEqual(grid.zone(x: 44, y: 50), "core")
        XCTAssertEqual(grid.zone(x: 60, y: 45), "open")
        XCTAssertFalse(grid.isWalkable(x: -1, y: 10))
        XCTAssertFalse(grid.isWalkable(x: 12, y: 4))
        XCTAssertTrue(grid.isWalkable(x: 45, y: 56))
    }
}

final class FrameClockTests: XCTestCase {
    func testWalkSpikeWalkAtFastForwardDoesNotCatchUpDetachedTime() {
        var clock = FrameClock()
        var stepper = FixedStepper(maxTicksPerFrame: Simulation.maxCatchUpTicks * 60)
        XCTAssertEqual(stepper.advance(by: clock.advance(to: 100) * 60), 0)
        XCTAssertGreaterThan(stepper.advance(by: clock.advance(to: 100 + 1.0 / 60) * 60), 0)
        // Reattaching the same WALK scene resets its frame and interpolation baselines.
        clock.reset()
        stepper = FixedStepper(maxTicksPerFrame: Simulation.maxCatchUpTicks * 60)
        XCTAssertEqual(stepper.advance(by: clock.advance(to: 700) * 60), 0)
        XCTAssertEqual(stepper.interpolation, 0)
        XCTAssertLessThanOrEqual(stepper.advance(by: clock.advance(to: 700 + 1.0 / 60) * 60), 21)
    }
}
