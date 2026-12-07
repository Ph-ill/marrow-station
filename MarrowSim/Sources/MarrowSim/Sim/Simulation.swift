import Foundation

/// Input from the app, applied at the start of the next tick so a seed plus a command log replays exactly (§12.2).
public enum Command: Equatable, Sendable {
    /// Walk intent from the stick in map axes (x right, y down). The magnitude is clamped to 1.
    /// The intent persists until the next `walk` command; send `walk(dx: 0, dy: 0)` to stop.
    case walk(dx: Double, dy: Double)
    case factory(FactoryCommand)
}

/// A continuous position in tile units, in map axes (x right, y down). Tile (x, y) spans [x, x+1) × [y, y+1).
public struct TilePosition: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// The deterministic world state, advanced by fixed ticks. No rendering, no wall-clock time.
public struct Simulation: Sendable {
    public static let ticksPerSecond = 20
    /// At most this many catch-up ticks per rendered frame (§12.2).
    public static let maxCatchUpTicks = 4
    /// Planet systems (Attention, signs) update at 1 Hz (§12.2).
    static let planetEveryTicks = UInt64(ticksPerSecond)

    public let seed: UInt64
    public let clock: CycleClock
    public var grid: TileGrid { factory.grid }
    public private(set) var factory: FactorySimulation
    /// Rejected factory commands from the most recent tick, in command order.
    public private(set) var factoryErrors: [FactoryError] = []
    public private(set) var tick: UInt64 = 0
    public private(set) var player: TilePosition
    /// The player position before the last tick, for render interpolation between ticks.
    public private(set) var previousPlayer: TilePosition
    public private(set) var signs: PlanetSigns

    var attention: Attention
    var rng: SimRNG
    private var walkX = 0.0
    private var walkY = 0.0
    private let walkTilesPerTick: Double
    private let intrusionPools: [[String]]

    public init(content: Content, seed: UInt64) {
        self.seed = seed
        clock = CycleClock(content: content)
        factory = FactorySimulation(content: content)
        attention = Attention(content: content)
        rng = SimRNG(seed: seed)
        walkTilesPerTick = content.simProfiles.sim.walkTilesPerSec / Double(Self.ticksPerSecond)
        let pools = content.text.intrusion
        intrusionPools = [pools.dormant, pools.stirring, pools.restless, pools.roused]
        let door = content.map.anchors.hab.door
        player = TilePosition(x: Double(door.x) + 0.5, y: Double(door.y) + 0.5)
        previousPlayer = player
        signs = PlanetSigns(tier: attention.tier, intrusion: nil)
    }

    public var elapsedSeconds: Double { Double(tick) / Double(Self.ticksPerSecond) }

    public var cyclePosition: CycleClock.Position { clock.position(atTick: tick) }

    public mutating func step(_ commands: [Command] = []) {
        factoryErrors.removeAll(keepingCapacity: true)
        previousPlayer = player
        for command in commands {
            apply(command)
        }
        walk()
        factory.step()
        tick += 1
        if tick % Self.planetEveryTicks == 0 {
            updatePlanet()
        }
    }

    private mutating func apply(_ command: Command) {
        switch command {
        case .walk(let dx, let dy):
            walkX = dx.isFinite ? dx : 0
            walkY = dy.isFinite ? dy : 0
        case .factory(let command):
            do { try factory.apply(command) }
            catch let error as FactoryError { factoryErrors.append(error) }
            catch { preconditionFailure("Unexpected factory error: \(error)") }
        }
    }

    private mutating func walk() {
        var dx = walkX, dy = walkY
        let magnitude = (dx * dx + dy * dy).squareRoot()
        guard magnitude > 0 else { return }
        if magnitude > 1 {
            dx /= magnitude
            dy /= magnitude
        }
        // Axis-separated so the player slides along walls instead of sticking to them.
        let nextX = player.x + dx * walkTilesPerTick
        if grid.isWalkable(x: Int(nextX.rounded(.down)), y: Int(player.y.rounded(.down))) {
            player.x = nextX
        }
        let nextY = player.y + dy * walkTilesPerTick
        if grid.isWalkable(x: Int(player.x.rounded(.down)), y: Int(nextY.rounded(.down))) {
            player.y = nextY
        }
    }

    private mutating func updatePlanet() {
        let tier = attention.tier
        let pool = intrusionPools[tier.rawValue]
        let line = pool.isEmpty ? nil : pool[rng.nextIndex(below: pool.count)]
        signs = PlanetSigns(tier: tier, intrusion: line)
    }

    /// FNV-1a over the full mutable state. Equal hashes after equal inputs prove the tick is deterministic.
    public var stateHash: UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        func mix(_ value: UInt64) {
            var v = value
            for _ in 0..<8 {
                hash ^= v & 0xFF
                hash &*= 0x0000_0100_0000_01B3
                v >>= 8
            }
        }
        mix(tick)
        mix(rng.state)
        mix(player.x.bitPattern)
        mix(player.y.bitPattern)
        mix(walkX.bitPattern)
        mix(walkY.bitPattern)
        mix(attention.value.bitPattern)
        mix(factory.stateHash)
        return hash
    }
}
