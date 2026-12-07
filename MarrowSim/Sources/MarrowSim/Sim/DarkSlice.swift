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
    }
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
    public private(set) var tick: UInt64 = 0
    public private(set) var aim = 0.0
    public var inside = false
    private let content: Content
    private let visitorAct: EventsFile.Encounter.Act
    private var cascadeTicks = 0
    private var snuffTicks = 0
    private var stepTicks = 0
    private var visitorTicks = 0
    private var exposureTicks = 0
    private var safeTicks = 0
    private var repairTicks = 0
    private var repairTarget: Int?
    private var downTicks = 0
    private var enteredNight = 0

    public init(content: Content, shortCycle: Bool = true) {
        self.content = content
        grid = TileGrid(content: content)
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
    mutating func sever(_ index: Int) {
        guard !lamps[index].severed else { return }
        lamps[index].severed = true
        caption("lamp snuffed", at: TilePosition(x: Double(lamps[index].x), y: Double(lamps[index].y)))
    }
    public mutating func step(_ input: Input = Input()) {
        captions.removeAll(keepingCapacity: true)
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
        let startingNight = phase == .night && enteredNight != cyclePosition.cycle
        if startingNight {
            enteredNight = cyclePosition.cycle
            spawnVisitor()
        }
        if phase == .dawn { visitor = nil }
        updateRepair(input.repair)
        updateCascade()
        if phase == .night && !startingNight { updateVisitor() }
        updateHold()
        if health == .down {
            downTicks += 1
            if downTicks >= ticks(content.events.down.wakeAfterSec) {
                player = TilePosition(x: 38.5, y: 56.5)
                lamps[0].severed = false
                health = .hurt; downTicks = 0; exposureTicks = 0
                caption("awake at the line", at: player)
            }
        }
    }
    private mutating func updateRepair(_ action: Bool) {
        let target = lamps.indices.first { lamps[$0].severed && hypot(Double(lamps[$0].x - Int(player.x)), Double(lamps[$0].y - Int(player.y))) <= 1 }
        guard action, health != .down, let target else { repairTicks = 0; repairTarget = nil; return }
        if repairTarget != target { repairTicks = 0; repairTarget = target }
        repairTicks += 1
        if repairTicks >= ticks(content.buildings.building("lamp")!.repair!.sec) {
            lamps[target].severed = false
            cascadeTicks = 0; repairTicks = 0; repairTarget = nil
            caption("lamp repaired", at: player)
        }
    }
    private mutating func updateCascade() {
        guard let first = lamps.firstIndex(where: { $0.severed }) else { cascadeTicks = 0; return }
        cascadeTicks += 1
        if cascadeTicks >= ticks(content.events.lampCascade.everySec) {
            cascadeTicks = 0
            if let next = lamps.indices.first(where: { $0 > first && !lamps[$0].severed }) { sever(next) }
        }
    }
    private mutating func spawnVisitor() {
        let radius = content.ui.vision.cone.night.radius + 1
        // Search the edge behind the cone for a walkable Dark foot tile.
        for i in 0..<72 {
            let angle = aim + .pi + Double(i) * .pi / 36
            let p = TilePosition(x: floor(player.x + cos(angle) * radius) + 0.5,
                                 y: floor(player.y - sin(angle) * radius) + 0.5)
            if grid.isWalkable(x: Int(p.x), y: Int(p.y)), classify(light(at: p)) == .dark, coneAmount(at: p) == 0 {
                visitor = p; visitorTicks = 0; stepTicks = 0; snuffTicks = 0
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
            snuffTicks += 1; stepTicks += 1
            if snuffTicks >= ticks(visitorAct.snuffEverySecUnwatched!) {
                snuffTicks = 0
                let nearest = lamps.indices.filter { !lamps[$0].severed }.min {
                    hypot(Double(lamps[$0].x) + 0.5 - p.x, Double(lamps[$0].y) + 0.5 - p.y) < hypot(Double(lamps[$1].x) + 0.5 - p.x, Double(lamps[$1].y) + 0.5 - p.y)
                }
                if let n = nearest, hypot(Double(lamps[n].x) + 0.5 - p.x, Double(lamps[n].y) + 0.5 - p.y) <= visitorAct.snuffRadius! { sever(n) }
            }
            if stepTicks >= ticks(visitorAct.stepEverySecUnwatched!) {
                stepTicks = 0
                for _ in 0..<Int(visitorAct.stepTiles!) {
                    guard let v = visitor else { break }
                    var best = v
                    var distance = hypot(v.x - player.x, v.y - player.y)
                    for (dx, dy) in [(1,0), (0,1), (-1,0), (0,-1)] {
                        let next = TilePosition(x: v.x + Double(dx), y: v.y + Double(dy))
                        let d = hypot(next.x - player.x, next.y - player.y)
                        if d < distance && grid.isWalkable(x: Int(next.x), y: Int(next.y)) {
                            best = next; distance = d
                        }
                    }
                    visitor = best
                }
                caption("step (close)", at: visitor ?? p)
            }
        }
        if let v = visitor, hypot(v.x - player.x, v.y - player.y) <= visitorAct.reachDistance!, playerLight != .lit, health != .down {
            health = .down; caption("Reach", at: v)
        }
    }
    private mutating func updateHold() {
        guard health != .down else { return }
        let hold = content.events.hold
        if cyclePosition.phase == .night && playerLight == .dark && !inside {
            safeTicks = 0; exposureTicks += 1
            let before = health
            if exposureTicks >= ticks(hold.toHurtSec + hold.toBleedingSec + hold.toDownSec) { health = .down }
            else if exposureTicks >= ticks(hold.toHurtSec + hold.toBleedingSec) { health = .bleeding }
            else if exposureTicks >= ticks(hold.toHurtSec), health == .fine { health = .hurt }
            if exposureTicks >= ticks(hold.telegraphSec), !holdTelegraph { holdTelegraph = true; caption("Hold", at: player) }
            if health != before { caption(health.rawValue, at: player) }
        } else {
            safeTicks += 1
            if safeTicks >= ticks(hold.resetSec) { exposureTicks = 0; holdTelegraph = false }
        }
    }
}
