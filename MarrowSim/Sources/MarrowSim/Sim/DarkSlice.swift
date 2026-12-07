import Foundation

/// M0.5 playground. All timers count fixed 20 Hz ticks; commands are sampled at tick start.
/// The shortened phase lengths are slice-only. Encounter, repair and damage timings stay unscaled.
public struct DarkSlice: Sendable {
    public enum Health: String, Sendable { case fine, hurt, bleeding, down }
    public enum Light: String, Sendable { case lit, dim, dark }
    public struct Lamp: Sendable, Equatable {
        public let x: Int
        public let y: Int
        public internal(set) var severed = false
        public internal(set) var snuffed = false
    }
    /// Slice-only station layout drawn by the placeholder art: deck plating, rock walls, the Hold pit.
    public enum Ground: String, Sendable { case plating, wall, hold }
    /// Where the run is. The slice ends at the Dawn after night 3; Down is temporary (20 s, then wake).
    public enum Outcome: String, Sendable { case playing, survived, lost }
    public enum DownCause: String, Sendable { case taken, down }
    public struct Caption: Sendable, Equatable {
        public let text: String
        /// Map axes; the app converts this into a directional arrow.
        public let dx: Double
        public let dy: Double
    }
    public struct Input: Sendable {
        public var walkX: Double
        public var walkY: Double
        public var aim: Double
        public var repair: Bool
        public init(walkX: Double = 0, walkY: Double = 0, aim: Double = 0, repair: Bool = false) {
            self.walkX = walkX; self.walkY = walkY; self.aim = aim; self.repair = repair
        }
    }

    public let grid: TileGrid
    public let clock: CycleClock
    public internal(set) var player = TilePosition(x: 38.5, y: 56.5)
    public internal(set) var lamps: [Lamp]
    public internal(set) var visitor: TilePosition?
    public private(set) var field: VisionField
    public private(set) var health: Health = .fine
    public private(set) var holdTelegraph = false
    public private(set) var captions: [Caption] = []
    /// Replaced on every step; consumers must process it after each tick, including catch-up ticks.
    public private(set) var soundEvents: [DarkSliceSoundEvent] = []
    public private(set) var tick: UInt64 = 0
    public private(set) var aim = 0.0
    public var inside = false
    /// Seconds left until a Down player wakes; 0 when not Down.
    public private(set) var downRemainingSec = 0.0
    /// Times the player went Down this run.
    public private(set) var downs = 0
    public private(set) var downCause: DownCause?
    public private(set) var outcome: Outcome = .playing
    private var ground: [Ground]
    private let content: Content
    private let visitorAct: EventsFile.Encounter.Act
    private var cascadeTicks = 0
    private var snuffTicks = 0
    private var visitorTicks = 0
    private var visitorWaypoint: TilePosition?
    private var exposureTicks = 0
    private var safeTicks = 0
    private var repairTicks = 0
    private var repairTarget: Int?
    private var downTicks = 0
    private var enteredNight = 0
    private var visitorSoundActive = false

    public init(content: Content, shortCycle: Bool = true) {
        self.content = content
        var grid = TileGrid(content: content)
        ground = Array(repeating: .wall, count: grid.width * grid.height)
        Self.carveStation(grid: &grid, ground: &ground)
        // 12 s Day, 6 s Dusk, 90 s Night, 6 s Dawn, scaled from Content defaults.
        let phases = content.events.cycle.phases.map {
            EventsFile.PhaseSpec(id: $0.id, sec: shortCycle ? $0.sec * ($0.id == .night ? 0.5 : $0.id == .day ? 12 / $0.sec : 6 / $0.sec) : $0.sec)
        }
        clock = CycleClock(phases: phases)
        lamps = (0..<6).map { Lamp(x: 38 + $0 * 5, y: 56) }
        visitorAct = content.events.events.first { $0.id == "visitor" }!.act
        var field = VisionField(width: grid.width, height: grid.height)
        for y in 0..<grid.height {
            for x in 0..<grid.width { field.setBlocked(!grid.isWalkable(x: x, y: y), x: x, y: y) }
        }
        self.field = field
        self.grid = grid
    }

    // MARK: Station layout

    /// Inclusive tile rectangles, x right and y down.
    private struct Area {
        let x0, y0, x1, y1: Int
        func contains(_ x: Int, _ y: Int) -> Bool { x >= x0 && x <= x1 && y >= y0 && y <= y1 }
    }
    /// Deck-plating floor: a west-east service corridor carrying the lamp line (y 56), the Hab room
    /// to its north and a south gallery. Sized so the Visitor's spawn ring (cone radius + 1 = 7)
    /// around the lamp line stays on walkable floor.
    private static let stationFloor = [Area(x0: 28, y0: 53, x1: 72, y1: 59), Area(x0: 40, y0: 48, x1: 52, y1: 52),
                               Area(x0: 30, y0: 60, x1: 70, y1: 62)]
    /// The Hold pit: an organic breach south of the gallery, joined to it by a three-tile doorway.
    private static let holdPit = Area(x0: 45, y0: 64, x1: 55, y1: 69)
    private static let holdDoorway = Area(x0: 49, y0: 63, x1: 51, y1: 63)
    /// Rock shell one tile thick around every floor area.
    private static let stationShell = Area(x0: 26, y0: 46, x1: 74, y1: 71)

    private static func carveStation(grid: inout TileGrid, ground: inout [Ground]) {
        for y in stationShell.y0...stationShell.y1 {
            for x in stationShell.x0...stationShell.x1 {
                let i = y * grid.width + x
                if stationFloor.contains(where: { $0.contains(x, y) }) || holdDoorway.contains(x, y) {
                    ground[i] = .plating
                    grid.setTerrain(.ground, x: x, y: y)
                } else if holdPit.contains(x, y) {
                    ground[i] = .hold
                    grid.setTerrain(.ground, x: x, y: y)
                } else {
                    ground[i] = .wall
                    grid.setTerrain(.rock, x: x, y: y)
                }
            }
        }
    }

    /// Placeholder-art ground for the dark slice; nil outside the station shell (the planet beyond).
    public func ground(x: Int, y: Int) -> Ground? {
        guard grid.contains(x: x, y: y), Self.stationShell.contains(x, y) else { return nil }
        return ground[y * grid.width + x]
    }

    public var cyclePosition: CycleClock.Position { clock.position(atTick: tick) }
    public var ambient: Double {
        let zone = grid.zone(x: Int(player.x), y: Int(player.y))
        let day = content.map.zones.first { $0.id == zone }?.ambientDay ?? content.map.defaultZone.ambientDay
        switch cyclePosition.phase {
        case .day: return day
        case .dusk: return day * (1 - cyclePosition.phaseProgress)
        case .night: return 0
        case .dawn: return day * cyclePosition.phaseProgress
        }
    }
    public var lightSources: [VisionField.Lamp] {
        let def = content.buildings.building("lamp")!
        // litWithin is the plateau; the existing linear light primitive supplies the outer falloff.
        return lamps.filter { !$0.severed }.map {
            VisionField.Lamp(x: $0.x, y: $0.y, radius: def.lightRadius!, edgeLight: def.edgeLight!, litWithin: def.litWithin!)
        }
    }
    public func light(at position: TilePosition) -> Double {
        let x = Int(position.x), y = Int(position.y)
        return field.light(x: x, y: y, lamps: lightSources, ambient: ambient)
    }
    public func classify(_ value: Double) -> Light {
        value >= content.ui.vision.lightLevels.lit ? .lit : value >= content.ui.vision.lightLevels.dim ? .dim : .dark
    }
    public var playerLight: Light { classify(light(at: player)) }
    public func coneAmount(at position: TilePosition) -> Double {
        let cone = content.ui.vision.cone.night
        // Tall sprites and encounters both sample the centre of the foot tile.
        return VisionCone.amount(dx: floor(position.x) + 0.5 - player.x,
                                 dy: player.y - floor(position.y) - 0.5, aim: aim,
                                 halfAngle: cone.halfAngle, radius: cone.radius,
                                 softTiles: content.ui.vision.coneSoftEdgeTiles)
    }
    public var visitorWatched: Bool {
        guard let visitor else { return false }
        return coneAmount(at: visitor) > 0.02 && field.hasLineOfSight(
            fromX: Int(player.x), fromY: Int(player.y), toX: Int(visitor.x), toY: Int(visitor.y))
    }
    public mutating func remember(x: Int, y: Int) { field.remember(x: x, y: y) }

    private func ticks(_ seconds: Double) -> Int { Int((seconds * Double(Simulation.ticksPerSecond)).rounded()) }
    private mutating func caption(_ text: String, at p: TilePosition) {
        captions.append(Caption(text: text, dx: p.x - player.x, dy: p.y - player.y))
    }
    mutating func sever(_ index: Int, snuffed: Bool = false) {
        guard !lamps[index].severed else { return }
        lamps[index].severed = true
        lamps[index].snuffed = snuffed
        let p = lampPosition(index)
        caption(snuffed ? "lamp snuffed" : "lamp severed", at: p)
        soundEvents.append(.lampSnuffed(dx: p.x - player.x, dy: p.y - player.y))
    }
    private func lampPosition(_ index: Int) -> TilePosition {
        TilePosition(x: Double(lamps[index].x) + 0.5, y: Double(lamps[index].y) + 0.5)
    }
    public static let nightsToSurvive = 3
    /// Slice-only loss budget; the first two Downs still wake after the content-defined delay.
    public static let downsToLose = 3
    public static let lampLineStart = TilePosition(x: 38.5, y: 56.5)

    public mutating func step(_ input: Input = Input()) {
        captions.removeAll(keepingCapacity: true)
        soundEvents.removeAll(keepingCapacity: true)
        soundEvents.append(.stationAmbience)
        guard outcome == .playing else { return }
        let wasDown = health == .down
        let previousPhase = cyclePosition.phase
        if input.aim.isFinite { aim = input.aim }
        if health != .down {
            let dx = input.walkX.isFinite ? input.walkX : 0
            let dy = input.walkY.isFinite ? input.walkY : 0
            let scale = content.simProfiles.sim.walkTilesPerSec / Double(Simulation.ticksPerSecond) / max(1, hypot(dx, dy))
            let x = player.x + dx * scale, y = player.y + dy * scale
            if grid.isWalkable(x: Int(floor(x)), y: Int(floor(player.y))) { player.x = x }
            if grid.isWalkable(x: Int(floor(player.x)), y: Int(floor(y))) { player.y = y }
        }
        tick += 1
        let phase = cyclePosition.phase
        if phase == .dusk && previousPhase != .dusk { soundEvents.append(.duskSiren) }
        let startingNight = phase == .night && enteredNight != cyclePosition.cycle
        if startingNight {
            enteredNight = cyclePosition.cycle
            if !wasDown { spawnVisitor() }
        }
        if phase == .dawn { visitor = nil }
        if phase == .dawn && cyclePosition.cycle >= Self.nightsToSurvive {
            outcome = .survived
            stopRepair()
            updateVisitorSound()
            updateDownCountdown()
            caption("survived three nights", at: player)
            return
        }
        updateRepair(input.repair)
        updateCascade()
        if phase == .night && !startingNight { updateVisitor() }
        updateHold()
        if wasDown {
            downTicks += 1
            if downTicks >= ticks(content.events.down.wakeAfterSec) {
                player = Self.lampLineStart
                lamps[0].severed = false
                lamps[0].snuffed = false
                health = .hurt; downTicks = 0; exposureTicks = 0; safeTicks = 0
                downCause = nil
                holdTelegraph = false
                caption("You wake at the lamp line", at: player)
                soundEvents.append(.wakeGasp)
            }
        }
        updateVisitorSound()
        updateDownCountdown()
    }

    /// Seconds until a Down player wakes (0 unless Down), for the on-screen countdown.
    public var downWakeAfterSec: Double { content.events.down.wakeAfterSec }

    private mutating func updateDownCountdown() {
        guard health == .down, outcome == .playing else { downRemainingSec = 0; return }
        let left = ticks(content.events.down.wakeAfterSec) - downTicks
        downRemainingSec = max(0, Double(left) / Double(Simulation.ticksPerSecond))
    }

    private mutating func goDown(_ cause: DownCause, at p: TilePosition) {
        guard health != .down else { return }
        health = .down
        downTicks = 0
        downs += 1
        downCause = cause
        visitor = nil
        stopRepair()
        if downs >= Self.downsToLose { outcome = .lost }
        updateDownCountdown()
        caption(cause == .taken ? "Taken by the Visitor" : "Down in the dark", at: p)
        if cause == .taken { soundEvents.append(.taken(dx: p.x - player.x, dy: p.y - player.y)) }
    }
    private mutating func stopRepair() {
        if repairTarget != nil { soundEvents.append(.repairStopped) }
        repairTicks = 0; repairTarget = nil
    }
    private mutating func updateRepair(_ action: Bool) {
        let target = lamps.indices.first { lamps[$0].severed && hypot(Double(lamps[$0].x - Int(player.x)), Double(lamps[$0].y - Int(player.y))) <= 1 }
        guard action, health != .down, let target else { stopRepair(); return }
        if repairTarget != target {
            stopRepair()
            repairTarget = target
            let p = lampPosition(target)
            soundEvents.append(.repairStarted(dx: p.x - player.x, dy: p.y - player.y))
        }
        repairTicks += 1
        if repairTicks >= ticks(content.buildings.building("lamp")!.repair!.sec) {
            lamps[target].severed = false
            lamps[target].snuffed = false
            cascadeTicks = 0; stopRepair()
            caption("lamp repaired", at: player)
            let p = lampPosition(target)
            soundEvents.append(.lampRelit(dx: p.x - player.x, dy: p.y - player.y))
        }
    }
    private mutating func updateCascade() {
        guard let first = lamps.firstIndex(where: { $0.severed }) else { cascadeTicks = 0; return }
        cascadeTicks += 1
        if cascadeTicks >= ticks(content.events.lampCascade.everySec) {
            cascadeTicks = 0
            if let next = lamps.indices.first(where: { $0 > first && !lamps[$0].severed }) {
                let p = lampPosition(next)
                soundEvents.append(.cascadeWave(dx: p.x - player.x, dy: p.y - player.y))
                sever(next)
            }
        }
    }
    private mutating func updateVisitorSound() {
        if let p = visitor, !visitorWatched, outcome == .playing {
            visitorSoundActive = true
            soundEvents.append(.visitorApproaching(dx: p.x - player.x, dy: p.y - player.y))
        } else if visitorSoundActive {
            visitorSoundActive = false
            soundEvents.append(.visitorSilent)
        }
    }
    private mutating func spawnVisitor() {
        let radius = content.ui.vision.cone.night.radius + 1
        // Prefer the outer ring, then search closer when a room is too small. A dark tile on
        // the far side of the station shell is not a usable spawn, even if it is nearby.
        for ring in stride(from: radius, through: 2.0, by: -1.0) {
            for i in 0..<72 {
                let angle = aim + .pi + Double(i) * .pi / 36
                let p = TilePosition(x: floor(player.x + cos(angle) * ring) + 0.5,
                                     y: floor(player.y - sin(angle) * ring) + 0.5)
                let x = Int(floor(p.x)), y = Int(floor(p.y))
                guard grid.isWalkable(x: x, y: y), hypot(p.x - player.x, p.y - player.y) >= 2,
                      classify(light(at: p)) == .dark, coneAmount(at: p) == 0,
                      field.hasLineOfSight(fromX: Int(player.x), fromY: Int(player.y), toX: x, toY: y),
                      nextTileOnRoute(fromX: x, fromY: y, toX: Int(player.x), toY: Int(player.y)) != nil else { continue }
                visitor = p; visitorTicks = 0; snuffTicks = 0; visitorWaypoint = nil
                caption("exhale (close)", at: p)
                return
            }
        }
    }
    private mutating func updateVisitor() {
        guard let p = visitor else { return }
        visitorTicks += 1
        if visitorTicks >= ticks(visitorAct.timeoutSec!) { visitor = nil; caption("exhale fades", at: p); return }
        if classify(light(at: p)) == .lit { visitor = nil; caption("exhale fades", at: p); return }
        if !visitorWatched {
            snuffTicks += 1
            if snuffTicks >= ticks(visitorAct.snuffEverySecUnwatched!) {
                snuffTicks = 0
                let nearest = lamps.indices.filter { !lamps[$0].severed }.min {
                    hypot(Double(lamps[$0].x) + 0.5 - p.x, Double(lamps[$0].y) + 0.5 - p.y) < hypot(Double(lamps[$1].x) + 0.5 - p.x, Double(lamps[$1].y) + 0.5 - p.y)
                }
                if let n = nearest, hypot(Double(lamps[n].x) + 0.5 - p.x, Double(lamps[n].y) + 0.5 - p.y) <= visitorAct.snuffRadius! { sever(n, snuffed: true) }
            }
            // Creep continuously at the GDD pace (stepTiles per stepEverySecUnwatched) instead of
            // teleporting whole tiles. Route through doorways instead of stalling at walls.
            creepTowardPlayer(from: p)
        }
        if let v = visitor, hypot(v.x - player.x, v.y - player.y) <= visitorAct.reachDistance!, playerLight != .lit, health != .down {
            goDown(.taken, at: v)
        }
    }
    /// Moves the Visitor a fraction of a tile toward the player along a shortest walkable route
    /// (breadth-first over the four neighbours), so rock walls and the Hold doorway are respected.
    private mutating func creepTowardPlayer(from p: TilePosition) {
        let perTick = visitorAct.stepTiles! / visitorAct.stepEverySecUnwatched! / Double(Simulation.ticksPerSecond)
        let px = Int(floor(player.x)), py = Int(floor(player.y))
        let vx = Int(floor(p.x)), vy = Int(floor(p.y))
        if let waypoint = visitorWaypoint, hypot(waypoint.x - p.x, waypoint.y - p.y) < 1e-8 { visitorWaypoint = nil }
        var target = visitorWaypoint ?? player
        if visitorWaypoint == nil && (vx != px || vy != py) {
            guard let next = nextTileOnRoute(fromX: vx, fromY: vy, toX: px, toY: py) else { return }
            // Head for the centre of the next route tile.
            target = TilePosition(x: Double(next.x) + 0.5, y: Double(next.y) + 0.5)
            visitorWaypoint = target
        }
        let dx = target.x - p.x, dy = target.y - p.y
        // Axis-aligned: take the dominant remaining axis first.
        var move = TilePosition(x: p.x, y: p.y)
        if abs(dx) >= abs(dy) && abs(dx) > 1e-9 {
            move.x += max(-perTick, min(perTick, dx))
        } else if abs(dy) > 1e-9 {
            move.y += max(-perTick, min(perTick, dy))
        } else {
            return
        }
        if grid.isWalkable(x: Int(floor(move.x)), y: Int(floor(move.y))) { visitor = move }
    }

    /// First tile to step into on a shortest 4-connected walkable route from start to goal
    /// (breadth-first search outward from the goal); nil if unreachable.
    private func nextTileOnRoute(fromX sx: Int, fromY sy: Int, toX tx: Int, toY ty: Int) -> (x: Int, y: Int)? {
        guard grid.isWalkable(x: sx, y: sy), grid.isWalkable(x: tx, y: ty) else { return nil }
        let w = grid.width
        // towardGoal[i] = the neighbour of i one step closer to the goal.
        var towardGoal = Array(repeating: -1, count: w * grid.height)
        towardGoal[ty * w + tx] = ty * w + tx
        var queue = [ty * w + tx]
        var head = 0
        while head < queue.count {
            let i = queue[head]; head += 1
            if i == sy * w + sx { break }
            let x = i % w, y = i / w
            for (dx, dy) in [(1, 0), (0, 1), (-1, 0), (0, -1)] {
                let nx = x + dx, ny = y + dy
                guard grid.isWalkable(x: nx, y: ny), towardGoal[ny * w + nx] == -1 else { continue }
                towardGoal[ny * w + nx] = i
                queue.append(ny * w + nx)
            }
        }
        let n = towardGoal[sy * w + sx]
        guard n >= 0, n != sy * w + sx else { return nil }
        return (n % w, n / w)
    }

    private mutating func updateHold() {
        guard health != .down else { return }
        let hold = content.events.hold
        if cyclePosition.phase == .night && playerLight == .dark && !inside {
            safeTicks = 0; exposureTicks += 1
            let before = health
            if exposureTicks >= ticks(hold.toHurtSec + hold.toBleedingSec + hold.toDownSec) { goDown(.down, at: player) }
            else if exposureTicks >= ticks(hold.toHurtSec + hold.toBleedingSec) { health = .bleeding }
            else if exposureTicks >= ticks(hold.toHurtSec), health == .fine { health = .hurt }
            if exposureTicks >= ticks(hold.telegraphSec), !holdTelegraph { holdTelegraph = true; caption("Hold", at: player) }
            if health != before && health != .down { caption(health.rawValue, at: player) }
        } else {
            safeTicks += 1
            if safeTicks >= ticks(hold.resetSec) { exposureTicks = 0; holdTelegraph = false }
        }
    }
}
