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
        /// Cascade warning; remains lit until the warning ends.
        public internal(set) var flickering = false
    }
    public struct Relay: Sendable, Equatable {
        public let position: TilePosition
        public internal(set) var broken = true
    }
    public private(set) var relay: Relay?
    /// Station ground exported from Tiled: deck plating, bulkheads, the Hold pit.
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
    public internal(set) var lamps: [Lamp] {
        didSet {
            // Flicker warnings change every tick without changing illumination.
            if lamps.count != oldValue.count || lamps.indices.contains(where: {
                lamps[$0].severed != oldValue[$0].severed ||
                    lamps[$0].x != oldValue[$0].x || lamps[$0].y != oldValue[$0].y
            }) {
                field.cacheLight(from: activeSources())
            }
        }
    }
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
    private var cascadeTarget: Int?
    private var snuffTicks = 0
    private var visitorTicks = 0
    private var visitorWaypoint: TilePosition?
    private var visitorDestination: TilePosition?
    private var exposureTicks = 0
    private var safeTicks = 0
    private var repairTicks = 0
    private enum RepairTarget: Equatable { case lamp(Int), relay }
    private var repairTarget: RepairTarget?
    private var downTicks = 0
    private var enteredNight = 0
    private var visitorSoundActive = false

    public init(content: Content, shortCycle: Bool = true) {
        self.content = content
        var grid = TileGrid(content: content)
        ground = Array(repeating: .wall, count: grid.width * grid.height)
        Self.carveStation(grid: &grid, ground: &ground, room: content.map.stationRoom)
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
        self.field.cacheLight(from: activeSources())
    }

    // MARK: Station layout

    /// The app renders the same Tiled room that scripts/export_station.py exports into map.json.
    /// Keeping only plain rows here leaves MarrowSim independent of SpriteKit and Tiled libraries.
    private static func carveStation(grid: inout TileGrid, ground: inout [Ground], room: MapFile.StationRoom) {
        for (row, cells) in room.rows.enumerated() {
            for (column, cell) in cells.enumerated() {
                let x = room.rect.x + column, y = room.rect.y + row
                let kind: Ground = cell == "#" ? .wall : cell == "H" ? .hold : .plating
                ground[y * grid.width + x] = kind
                grid.setTerrain(kind == .wall ? .rock : .ground, x: x, y: y)
            }
        }
    }

    public func ground(x: Int, y: Int) -> Ground? {
        guard grid.contains(x: x, y: y), content.map.stationRoom.rect.contains(x: x, y: y) else { return nil }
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
    public var lightSources: [VisionField.Lamp] { field.cachedSources ?? activeSources() }

    private func activeSources() -> [VisionField.Lamp] {
        let def = content.buildings.building("lamp")!
        // litWithin is the plateau; the existing linear light primitive supplies the outer falloff.
        return lamps.filter { !$0.severed }.map {
            VisionField.Lamp(x: $0.x, y: $0.y, radius: def.lightRadius!, edgeLight: def.edgeLight!, litWithin: def.litWithin!)
        }
    }
    public func light(at position: TilePosition) -> Double {
        let x = Int(position.x), y = Int(position.y)
        return field.activeLight(x: x, y: y, ambient: ambient)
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
        lamps[index].flickering = false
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
            breakRelay()
            if !wasDown { spawnVisitor() }
        }
        if phase == .dawn { visitor = nil }
        if phase == .dawn && previousPhase != .dawn && relay?.broken == true {
            downs += content.events.darkSlice.relay.failDowns
            caption("Relay lost", at: relay!.position)
            if downs >= Self.downsToLose { outcome = .lost }
        }
        if outcome == .lost {
            stopRepair(); updateVisitorSound(); updateDownCountdown()
            return
        }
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
        let lamp = lamps.indices.first { lamps[$0].severed && hypot(Double(lamps[$0].x - Int(player.x)), Double(lamps[$0].y - Int(player.y))) <= 1 }
        let target: RepairTarget?
        if let relay, relay.broken,
           hypot(relay.position.x - player.x, relay.position.y - player.y) <= content.events.darkSlice.relay.repairRangeTiles {
            target = .relay
        } else { target = lamp.map { .lamp($0) } }
        guard action, health != .down, let target else { stopRepair(); return }
        let p: TilePosition
        let seconds: Double
        switch target {
        case .relay:
            p = relay!.position; seconds = content.events.darkSlice.relay.repairSec
        case .lamp(let index):
            p = lampPosition(index); seconds = content.buildings.building("lamp")!.repair!.sec
        }
        if repairTarget != target {
            stopRepair()
            repairTarget = target
            soundEvents.append(.repairStarted(dx: p.x - player.x, dy: p.y - player.y))
        }
        repairTicks += 1
        if repairTicks >= ticks(seconds) {
            stopRepair()
            switch target {
            case .relay:
                relay!.broken = false
                caption("relay fixed", at: p)
                soundEvents.append(.relayFixed(dx: p.x - player.x, dy: p.y - player.y))
            case .lamp(let index):
                lamps[index].severed = false; lamps[index].snuffed = false
                cascadeTicks = 0
                caption("lamp repaired", at: p)
                soundEvents.append(.lampRelit(dx: p.x - player.x, dy: p.y - player.y))
            }
        }
    }

    /// Flood from the full lamp line's footprint, so severed lamps cannot shorten the errand.
    /// Distances count walkable tile steps around walls, including the Hold doorway.
    func relayCandidates() -> [TilePosition] {
        let def = content.buildings.building("lamp")!
        let sources = lamps.map { VisionField.Lamp(x: $0.x, y: $0.y, radius: def.lightRadius!, edgeLight: def.edgeLight!, litWithin: def.litWithin!) }
        let w = grid.width
        var distances = Array(repeating: -1, count: w * grid.height)
        var queue: [Int] = []
        for y in 0..<grid.height {
            for x in 0..<w where grid.isWalkable(x: x, y: y) {
                if classify(field.light(x: x, y: y, lamps: sources, ambient: 0)) != .dark {
                    distances[y * w + x] = 0; queue.append(y * w + x)
                }
            }
        }
        var head = 0
        while head < queue.count {
            let i = queue[head]; head += 1
            for (dx, dy) in [(1, 0), (0, 1), (-1, 0), (0, -1)] {
                let x = i % w + dx, y = i / w + dy
                guard grid.isWalkable(x: x, y: y), distances[y * w + x] == -1 else { continue }
                distances[y * w + x] = distances[i] + 1; queue.append(y * w + x)
            }
        }
        return queue.filter { distances[$0] >= content.events.darkSlice.relay.minDistanceFromLightTiles }.map {
            TilePosition(x: Double($0 % w) + 0.5, y: Double($0 / w) + 0.5)
        }
    }

    private mutating func breakRelay() {
        stopRepair()
        let candidates = relayCandidates()
        // Content validation ensures there is a reachable candidate for the shipped lamp line.
        guard !candidates.isEmpty else { return }
        let p = candidates[(cyclePosition.cycle - 1) % candidates.count]
        relay = Relay(position: p)
        caption("relay down", at: p)
        soundEvents.append(.relayBroken(dx: p.x - player.x, dy: p.y - player.y))
    }
    private mutating func updateCascade() {
        for i in lamps.indices where lamps[i].flickering { lamps[i].flickering = false }
        guard let first = lamps.firstIndex(where: { $0.severed }),
              let next = lamps.indices.first(where: { $0 > first && !lamps[$0].severed }) else {
            cascadeTicks = 0; cascadeTarget = nil
            return
        }
        // If a Visitor snuffs the pending lamp, give its successor a full warning too.
        if cascadeTarget != next { cascadeTicks = 0; cascadeTarget = next }
        cascadeTicks += 1
        let interval = ticks(content.events.lampCascade.everySec)
        if cascadeTicks >= interval {
            cascadeTicks = 0; cascadeTarget = nil
            let p = lampPosition(next)
            soundEvents.append(.cascadeWave(dx: p.x - player.x, dy: p.y - player.y))
            sever(next)
        } else {
            lamps[next].flickering = cascadeTicks >= interval - ticks(content.events.lampCascade.flickerSec)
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
            // The former remote-snuff interval is now a pause between physical lamp visits.
            if snuffTicks > 0 { snuffTicks -= 1 }
            if snuffTicks == 0, let target = nearestLampToSnuff(from: p) {
                creep(from: p, toward: target.edge, avoidingLight: true)
                if let v = visitor, classify(light(at: v)) != .lit,
                   hypot(target.edge.x - v.x, target.edge.y - v.y) <= visitorAct.snuffEdgeToleranceTiles! + 1e-8 {
                    sever(target.index, snuffed: true)
                    visitorWaypoint = nil
                    snuffTicks = ticks(visitorAct.snuffEverySecUnwatched!)
                }
            } else {
                creep(from: p, toward: player)
            }
        }
        if let v = visitor, hypot(v.x - player.x, v.y - player.y) <= visitorAct.reachDistance!, playerLight != .lit, health != .down {
            goDown(.taken, at: v)
        }
    }
    private func nearestLampToSnuff(from p: TilePosition) -> (index: Int, edge: TilePosition)? {
        let candidates = lamps.indices.filter {
            let lamp = lampPosition($0)
            return !lamps[$0].severed && hypot(lamp.x - p.x, lamp.y - p.y) <= visitorAct.snuffRadius!
        }.sorted {
            let a = lampPosition($0), b = lampPosition($1)
            let da = hypot(a.x - p.x, a.y - p.y), db = hypot(b.x - p.x, b.y - p.y)
            return da == db ? $0 < $1 : da < db
        }
        guard !candidates.isEmpty else { return nil }
        // Flood only dim/dark ground: a route through any lamp's light would banish it.
        let ambient = self.ambient
        let w = grid.width, start = Int(floor(p.y)) * w + Int(floor(p.x))
        guard grid.isWalkable(x: Int(floor(p.x)), y: Int(floor(p.y))) else { return nil }
        var seen = Array(repeating: false, count: w * grid.height)
        var queue = [start], head = 0
        seen[start] = true
        while head < queue.count {
            let i = queue[head]; head += 1
            for (dx, dy) in [(1, 0), (0, 1), (-1, 0), (0, -1)] {
                let x = i % w + dx, y = i / w + dy
                guard grid.isWalkable(x: x, y: y), !seen[y * w + x] else { continue }
                seen[y * w + x] = true
                if classify(field.activeLight(x: x, y: y, ambient: ambient)) != .lit {
                    queue.append(y * w + x)
                }
            }
        }
        for index in candidates {
            let lamp = lamps[index]
            // Among equally close edges prefer the shortest route (BFS order), then fixed
            // neighbour order. This keeps the chosen edge stable as the Visitor approaches.
            if let edge = queue.min(by: {
                let ax = $0 % w - lamp.x, ay = $0 / w - lamp.y
                let bx = $1 % w - lamp.x, by = $1 / w - lamp.y
                return ax * ax + ay * ay < bx * bx + by * by
            }) {
                let ex = edge % w - lamp.x, ey = edge / w - lamp.y
                let distanceSquared = ex * ex + ey * ey
                let radius = Int(Double(distanceSquared).squareRoot().rounded(.up))
                var closerEdgeExists = false
                for y in max(0, lamp.y - radius)...min(grid.height - 1, lamp.y + radius) {
                    for x in max(0, lamp.x - radius)...min(w - 1, lamp.x + radius) {
                        let dx = x - lamp.x, dy = y - lamp.y
                        guard dx * dx + dy * dy < distanceSquared, grid.isWalkable(x: x, y: y) else { continue }
                        if classify(field.activeLight(x: x, y: y, ambient: ambient)) != .lit {
                            closerEdgeExists = true
                            break
                        }
                    }
                    if closerEdgeExists { break }
                }
                // A farther tile on this side of an impassable light barrier is not the
                // lamp's edge. Skip this lamp if all of its nearest edge tiles are unreachable.
                if !closerEdgeExists {
                    return (index, TilePosition(x: Double(edge % w) + 0.5, y: Double(edge / w) + 0.5))
                }
            }
        }
        return nil
    }
    /// Moves the Visitor a fraction of a tile toward its destination along a shortest walkable route
    /// (breadth-first over the four neighbours), so rock walls and the Hold doorway are respected.
    private mutating func creep(from p: TilePosition, toward destination: TilePosition, avoidingLight: Bool = false) {
        if visitorDestination != destination { visitorWaypoint = nil; visitorDestination = destination }
        let perTick = visitorAct.stepTiles! / visitorAct.stepEverySecUnwatched! / Double(Simulation.ticksPerSecond)
        let px = Int(floor(destination.x)), py = Int(floor(destination.y))
        let vx = Int(floor(p.x)), vy = Int(floor(p.y))
        if let waypoint = visitorWaypoint, hypot(waypoint.x - p.x, waypoint.y - p.y) < 1e-8 { visitorWaypoint = nil }
        var target = visitorWaypoint ?? destination
        if visitorWaypoint == nil && (vx != px || vy != py) {
            guard let next = nextTileOnRoute(fromX: vx, fromY: vy, toX: px, toY: py, avoidingLight: avoidingLight) else { return }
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
        if grid.isWalkable(x: Int(floor(move.x)), y: Int(floor(move.y))),
           !avoidingLight || classify(light(at: move)) != .lit { visitor = move }
    }

    /// First tile to step into on a shortest 4-connected walkable route from start to goal
    /// (breadth-first search outward from the goal); nil if unreachable.
    private func nextTileOnRoute(fromX sx: Int, fromY sy: Int, toX tx: Int, toY ty: Int, avoidingLight: Bool = false) -> (x: Int, y: Int)? {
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
                if avoidingLight && classify(light(at: TilePosition(x: Double(nx) + 0.5, y: Double(ny) + 0.5))) == .lit { continue }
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

extension DarkSlice {
    /// FNV-1a over mutable state in fixed order, including this tick's outputs.
    /// Compare runs with the same content and clock configuration.
    public var stateHash: UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        func mix(_ value: UInt64) {
            var value = value
            for _ in 0..<8 {
                hash ^= value & 0xFF
                hash &*= 0x0000_0100_0000_01B3
                value >>= 8
            }
        }
        func integer(_ value: Int) { mix(UInt64(bitPattern: Int64(value))) }
        func flag(_ value: Bool) { mix(value ? 1 : 0) }
        func string(_ value: String) {
            integer(value.utf8.count)
            for byte in value.utf8 { mix(UInt64(byte)) }
        }
        func pair(_ x: Double, _ y: Double) { mix(x.bitPattern); mix(y.bitPattern) }
        func position(_ p: TilePosition?) {
            flag(p != nil)
            if let p { pair(p.x, p.y) }
        }

        mix(tick)
        position(player); mix(aim.bitPattern); flag(inside)
        string(health.rawValue); flag(holdTelegraph)
        mix(downRemainingSec.bitPattern); integer(downs)
        string(downCause?.rawValue ?? ""); string(outcome.rawValue)
        position(relay?.position)
        if let relay { flag(relay.broken) }
        integer(lamps.count)
        for lamp in lamps {
            integer(lamp.x); integer(lamp.y)
            flag(lamp.severed); flag(lamp.snuffed); flag(lamp.flickering)
        }
        integer(cascadeTicks); integer(cascadeTarget ?? -1); integer(snuffTicks)
        position(visitor); integer(visitorTicks)
        position(visitorWaypoint); position(visitorDestination); flag(visitorSoundActive)
        integer(exposureTicks); integer(safeTicks); integer(repairTicks)
        switch repairTarget {
        case nil: mix(0)
        case .lamp(let index): mix(1); integer(index)
        case .relay: mix(2)
        }
        integer(downTicks); integer(enteredNight)
        for remembered in field.rememberedTiles { flag(remembered) }
        integer(captions.count)
        for caption in captions { string(caption.text); pair(caption.dx, caption.dy) }
        integer(soundEvents.count)
        for event in soundEvents {
            switch event {
            case .stationAmbience: mix(0)
            case .duskSiren: mix(1)
            case let .lampSnuffed(x, y): mix(2); pair(x, y)
            case let .relayBroken(x, y): mix(3); pair(x, y)
            case let .relayFixed(x, y): mix(4); pair(x, y)
            case let .cascadeWave(x, y): mix(5); pair(x, y)
            case let .repairStarted(x, y): mix(6); pair(x, y)
            case .repairStopped: mix(7)
            case let .lampRelit(x, y): mix(8); pair(x, y)
            case let .visitorApproaching(x, y): mix(9); pair(x, y)
            case .visitorSilent: mix(10)
            case let .taken(x, y): mix(11); pair(x, y)
            case .wakeGasp: mix(12)
            }
        }
        return hash
    }
}
