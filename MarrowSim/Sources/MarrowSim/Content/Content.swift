import Foundation

/// All tunables, decoded and validated from `Content/*.json` (the app bundle's copy of `data/*.json`).
public struct Content: Sendable {
    public static let fileNames = [
        "buildings.json", "events.json", "map.json", "quotas.json", "schema.json",
        "sim_profiles.json", "tech.json", "text.json", "ui.json",
    ]

    public let buildings: BuildingsFile
    public let factory: FactoryContent
    public let events: EventsFile
    public let map: MapFile
    public let quotas: QuotasFile
    public let schema: SchemaFile
    public let simProfiles: SimProfilesFile
    public let tech: TechFile
    public let text: TextFile
    public let ui: UIFile

    /// Loads every file in `fileNames` from `directory`. Throws `ContentError` listing every issue found.
    public static func load(from directory: URL) throws -> Content {
        var files: [String: Data] = [:]
        for name in fileNames {
            if let data = try? Data(contentsOf: directory.appendingPathComponent(name)) {
                files[name] = data
            }
        }
        return try load(files: files)
    }

    /// Decodes and validates content from in-memory file data keyed by file name.
    public static func load(files: [String: Data]) throws -> Content {
        var issues: [ContentIssue] = []
        let decoder = JSONDecoder()

        func decode<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
            guard let data = files[name] else {
                issues.append(ContentIssue(file: name, path: "", message: "file is missing from the content directory"))
                return nil
            }
            do {
                return try decoder.decode(T.self, from: data)
            } catch {
                issues.append(.decoding(file: name, error: error))
                return nil
            }
        }

        let buildings = decode(BuildingsFile.self, "buildings.json")
        // Package-supplied geometry and the item catalog complement the shipped data files.
        // In-memory callers can override the resource to validate edited content.
        var factoryFiles = files
        if factoryFiles["FactoryContent.json"] == nil,
           let url = Bundle.module.url(forResource: "FactoryContent", withExtension: "json") {
            factoryFiles["FactoryContent.json"] = try? Data(contentsOf: url)
        }
        let factory: FactoryContent?
        if let data = factoryFiles["FactoryContent.json"] {
            do { factory = try decoder.decode(FactoryContent.self, from: data) }
            catch {
                issues.append(.decoding(file: "FactoryContent.json", error: error))
                factory = nil
            }
        } else {
            issues.append(ContentIssue(file: "FactoryContent.json", path: "", message: "package resource is missing"))
            factory = nil
        }
        let events = decode(EventsFile.self, "events.json")
        let map = decode(MapFile.self, "map.json")
        let quotas = decode(QuotasFile.self, "quotas.json")
        let schema = decode(SchemaFile.self, "schema.json")
        let simProfiles = decode(SimProfilesFile.self, "sim_profiles.json")
        let tech = decode(TechFile.self, "tech.json")
        let text = decode(TextFile.self, "text.json")
        let ui = decode(UIFile.self, "ui.json")

        guard let buildings, let factory, let events, let map, let quotas, let schema,
              let simProfiles, let tech, let text, let ui else {
            throw ContentError(issues: issues)
        }

        let content = Content(buildings: buildings, factory: factory, events: events, map: map, quotas: quotas, schema: schema,
                              simProfiles: simProfiles, tech: tech, text: text, ui: ui)
        var validator = ContentValidator()
        content.validate(into: &validator)
        if !validator.issues.isEmpty {
            throw ContentError(issues: validator.issues)
        }
        let slice = DarkSlice(content: content)
        guard !slice.relayCandidates().isEmpty else {
            throw ContentError(issues: [ContentIssue(file: "events.json", path: "darkSlice.relay.minDistanceFromLightTiles",
                                                    message: "no dark relay tile reachable from the lamp line at this distance")])
        }
        return content
    }
}

struct ContentValidator {
    private(set) var issues: [ContentIssue] = []

    mutating func check(_ condition: Bool, _ file: String, _ path: String, _ message: @autoclosure () -> String) {
        if !condition {
            issues.append(ContentIssue(file: file, path: path, message: message()))
        }
    }

    mutating func checkEnum(_ value: String, _ allowed: [String], enumName: String, _ file: String, _ path: String) {
        check(allowed.contains(value), file, path, "'\(value)' is not in schema enum \(enumName)")
    }

    mutating func checkUnique(_ ids: [String], _ file: String, _ path: String) {
        var seen = Set<String>()
        for (i, id) in ids.enumerated() {
            check(seen.insert(id).inserted, file, "\(path)[\(i)].id", "duplicate id '\(id)'")
        }
    }
}

extension Content {
    // A Swift-side subset of model/schema_check.py, plus the invariants the game code relies on.
    func validate(into v: inout ContentValidator) {
        let enums = schema

        validateFactory(into: &v)

        // events.json: the cycle
        let phases = events.cycle.phases
        v.check(phases.map(\.id) == Phase.allCases, "events.json", "cycle.phases",
                "phases must be exactly \(Phase.allCases.map(\.rawValue)) in that order, got \(phases.map(\.id.rawValue))")
        for (i, phase) in phases.enumerated() {
            v.check(phase.sec > 0, "events.json", "cycle.phases[\(i)].sec", "phase length must be > 0, got \(phase.sec)")
            v.checkEnum(phase.id.rawValue, enums.values("phase"), enumName: "phase", "events.json", "cycle.phases[\(i)].id")
        }

        let relay = events.darkSlice.relay
        for (key, value) in [("repairSec", relay.repairSec), ("blinkSec", relay.blinkSec)] {
            v.check(value.isFinite && value >= 1 / Double(Simulation.ticksPerSecond) && value <= (phases.map(\.sec).max() ?? 0),
                    "events.json", "darkSlice.relay.\(key)", "must be at least one tick and no longer than a phase")
        }
        v.check(relay.repairRangeTiles.isFinite && relay.repairRangeTiles > 0 && relay.repairRangeTiles <= 1,
                "events.json", "darkSlice.relay.repairRangeTiles", "must be within one tile")
        v.check((1...DarkSlice.downsToLose).contains(relay.failDowns),
                "events.json", "darkSlice.relay.failDowns", "must fit the slice Down budget")
        v.check(relay.minDistanceFromLightTiles > 0 && relay.minDistanceFromLightTiles <= map.width * map.height,
                "events.json", "darkSlice.relay.minDistanceFromLightTiles", "must be a positive distance within the map")

        let cascade = events.lampCascade
        v.check(cascade.flickerSec.isFinite && cascade.flickerSec >= 1 / Double(Simulation.ticksPerSecond)
                && cascade.flickerSec < cascade.everySec,
                "events.json", "lampCascade.flickerSec", "warning must last at least one tick and be shorter than the cascade interval")
        if let act = events.events.first(where: { $0.id == "visitor" })?.act {
            v.check(act.snuffEdgeToleranceTiles.map { $0.isFinite && $0 > 0 && $0 < 0.5 } == true,
                    "events.json", "events#visitor.act.snuffEdgeToleranceTiles", "edge arrival tolerance must be positive and less than half a tile")
        }

        // events.json: Attention tiers (start at 0, strictly ascending in schema order)
        let tierNames = enums.values("tier")
        v.check(Set(events.attention.tiers.keys) == Set(tierNames), "events.json", "attention.tiers",
                "keys must be the schema tiers \(tierNames), got \(events.attention.tiers.keys.sorted())")
        let thresholds = tierNames.compactMap { events.attention.tiers[$0] }
        if thresholds.count == tierNames.count, let first = thresholds.first {
            v.check(first == 0, "events.json", "attention.tiers.\(tierNames[0])", "the lowest tier must start at 0")
            for i in 1..<thresholds.count {
                v.check(thresholds[i] > thresholds[i - 1], "events.json", "attention.tiers.\(tierNames[i])",
                        "tiers must ascend: \(thresholds[i]) is not above \(thresholds[i - 1])")
            }
        }

        // quotas.json
        for (i, quota) in quotas.quotas.enumerated() {
            let path = "quotas[\(i)]"
            v.check(quota.cycle == i + 1, "quotas.json", "\(path).cycle", "quotas must be listed for cycles 1, 2, 3... in order")
            v.check(!quota.items.isEmpty, "quotas.json", "\(path).items", "a quota needs at least one item")
            for (item, count) in quota.items.sorted(by: { $0.key < $1.key }) {
                v.checkEnum(item, enums.values("cargo"), enumName: "cargo", "quotas.json", "\(path).items.\(item)")
                v.check(count > 0, "quotas.json", "\(path).items.\(item)", "item count must be > 0")
            }
            v.check(text.quota[quota.note] != nil, "quotas.json", "\(path).note", "'\(quota.note)' is missing from text.json quota")
        }
        let hatch = quotas.hatch
        v.check(Set(hatch.nightPayPhases).isSubset(of: Set(hatch.openPhases)), "quotas.json", "hatch.nightPayPhases",
                "night-pay phases must also be open phases")
        v.check(hatch.nightPayMult > 1, "quotas.json", "hatch.nightPayMult", "must exceed 1, got \(hatch.nightPayMult)")
        v.check(hatch.itemsPerSec > 0, "quotas.json", "hatch.itemsPerSec", "must be > 0")

        // map.json
        let (w, h) = (map.width, map.height)
        let room = map.stationRoom
        v.check(room.rect.isInside(width: w, height: h), "map.json", "stationRoom.rect", "station room must lie inside map")
        v.check(room.rows.count == room.rect.height && room.rows.allSatisfy {
            $0.count == room.rect.width && $0.allSatisfy { "#.H".contains($0) }
        }, "map.json", "stationRoom.rows", "expected rect-sized rows using #, . and H")
        v.check(map.seed >= 0, "map.json", "seed", "seed must be nonnegative")
        v.check(w > 0 && h > 0, "map.json", "size", "map size must be positive, got [\(w), \(h)]")
        v.checkEnum(map.defaultZone.id, ["open"] + enums.values("zone"), enumName: "zone", "map.json", "defaultZone.id")
        for (i, zone) in map.zones.enumerated() {
            v.checkEnum(zone.id, enums.values("zone"), enumName: "zone", "map.json", "zones[\(i)].id")
            v.check(zone.rect.isInside(width: w, height: h), "map.json", "zones[\(i)].rect", "rect lies outside the \(w)x\(h) map")
        }
        v.checkUnique(map.zones.map(\.id), "map.json", "zones")
        for (i, area) in map.impassable.enumerated() {
            v.check(area.rect.isInside(width: w, height: h), "map.json", "impassable[\(i)].rect", "rect lies outside the \(w)x\(h) map")
        }
        for (i, area) in map.rock.enumerated() {
            v.check(area.rect.isInside(width: w, height: h), "map.json", "rock[\(i)].rect", "rect lies outside the \(w)x\(h) map")
        }
        let spotSize = buildings.building("drill")?.size ?? TilePoint(x: 1, y: 1)
        for (i, spot) in map.spots.enumerated() {
            v.checkEnum(spot.resource, enums.values("resource"), enumName: "resource", "map.json", "spots[\(i)].resource")
            v.check(TileRect(origin: spot.pos, size: spotSize).isInside(width: w, height: h), "map.json", "spots[\(i)].pos",
                    "spot footprint lies outside the map")
            v.check(spot.perTile > 0, "map.json", "spots[\(i)].perTile", "must be > 0")
        }
        v.checkUnique(map.spots.map(\.id), "map.json", "spots")
        let anchors = map.anchors
        v.check(TileRect(origin: anchors.hab.pos, size: anchors.hab.size).isInside(width: w, height: h),
                "map.json", "anchors.hab", "Hab footprint lies outside the map")
        v.check(TileRect(origin: anchors.gland.pos, size: anchors.gland.size).isInside(width: w, height: h),
                "map.json", "anchors.gland", "Gland footprint lies outside the map")
        let singleTile = TilePoint(x: 1, y: 1)
        let hatchSize = buildings.building("remittance_hatch")?.size ?? singleTile
        for (name, pos, size) in [("hatchA", anchors.hatchA, hatchSize), ("hatchB", anchors.hatchB, hatchSize),
                                  ("hab.door", anchors.hab.door, singleTile)] {
            v.check(TileRect(origin: pos, size: size).isInside(width: w, height: h),
                    "map.json", "anchors.\(name)", "anchor lies outside the map")
        }

        // ui.json
        v.check(ui.frame.count == 2 && ui.frameWidth > 0 && ui.frameHeight > 0, "ui.json", "frame", "frame must be [w, h] > 0")
        v.check(ui.camera.tilePt > 0, "ui.json", "camera.tilePt", "must be > 0")
        v.check(ui.camera.smoothingSec >= 0, "ui.json", "camera.smoothingSec", "must be >= 0")
        v.check(ui.camera.projection == "top_down_three_quarter", "ui.json", "camera.projection",
                "the camera is Factorio-style 3/4, not \(ui.camera.projection)")
        v.check(ui.camera.spritesYSorted && ui.camera.tallSpritesOverhangUp, "ui.json", "camera.spritesYSorted",
                "tall sprites overhang up and are y-sorted")
        v.check(ui.camera.losGrid == "square", "ui.json", "camera.losGrid", "line of sight stays on the square grid")
        let vision = ui.vision
        v.check(vision.losHz > 0, "ui.json", "vision.losHz", "must be > 0")
        v.check(vision.coneSoftEdgeTiles >= 0, "ui.json", "vision.coneSoftEdgeTiles", "must be >= 0")
        v.check(vision.cone.day.radius > 0 && vision.cone.night.radius > 0, "ui.json", "vision.cone", "radii must be > 0")
        v.check(vision.cone.day.halfAngleDeg > 0 && vision.cone.night.halfAngleDeg > 0
                    && vision.cone.day.halfAngleDeg < 180 && vision.cone.night.halfAngleDeg < 180,
                "ui.json", "vision.cone", "half-angles must be in (0, 180) degrees")
        v.check(vision.perceptionTiles.lit >= vision.perceptionTiles.dim
                    && vision.perceptionTiles.dim >= vision.perceptionTiles.dark && vision.perceptionTiles.dark > 0,
                "ui.json", "vision.perceptionTiles", "lit ≥ dim ≥ dark > 0")
        v.check(vision.lightLevels.lit > vision.lightLevels.dim && vision.lightLevels.dim > 0,
                "ui.json", "vision.lightLevels", "lit must be above dim, and dim above 0")
        v.check(vision.memory.brightness > 0 && vision.memory.brightness <= 1, "ui.json", "vision.memory.brightness",
                "must be in (0, 1]")
        v.check(vision.memory.desaturate >= 0 && vision.memory.desaturate <= 1, "ui.json", "vision.memory.desaturate",
                "must be in [0, 1]")
        v.check(Self.isHexColour(vision.memory.unseenColour), "ui.json", "vision.memory.unseenColour",
                "must be #RRGGBB")
        let stick = ui.walkModeHud.stickZone
        v.check(stick.x >= 0 && stick.y >= 0 && stick.width > 0 && stick.height > 0
                    && stick.x + stick.width <= ui.frameWidth && stick.y + stick.height <= ui.frameHeight,
                "ui.json", "walkModeHud.stickZone", "stick zone must lie inside the frame")
        v.check(ui.input.stickZoneFraction > 0 && ui.input.stickZoneFraction <= 1, "ui.json", "input.stickZoneFraction",
                "must be in (0, 1]")
        let grid = ui.input.buttonGrid
        v.check(ui.gutter > 0, "ui.json", "gutter", "must be > 0")
        v.check(ui.minLabelPt >= 11, "ui.json", "minLabelPt", "labels must be at least 11 pt")
        v.check(grid.buttonPt == ui.minTouch && grid.buttonPt > 0, "ui.json", "input.buttonGrid.buttonPt",
                "hit rects must equal minTouch")
        v.check(grid.pitchPt - grid.buttonPt >= grid.minGapPt, "ui.json", "input.buttonGrid.pitchPt",
                "pitch must leave minGapPt between hit rects")
        v.check(grid.buttons == ["context", "tool", "sprint", "build"], "ui.json", "input.buttonGrid.buttons",
                "walk buttons are context, tool, sprint, build")
        let walk = ui.walkModeHud
        for (name, rect) in [("buildButton", walk.buildButton), ("sprintButton", walk.sprintButton),
                             ("toolButton", walk.toolButton), ("contextButton", walk.contextButton)] {
            let square = rect.width == grid.buttonPt && rect.height == grid.buttonPt
                && rect.x >= 0 && rect.y >= 0
                && rect.x + rect.width <= ui.frameWidth && rect.y + rect.height <= ui.frameHeight
            v.check(square, "ui.json", "walkModeHud.\(name)", "must be a buttonPt square inside the frame")
        }
        let build = walk.buildButton, sprint = walk.sprintButton, tool = walk.toolButton, context = walk.contextButton
        let onPitch = abs(sprint.x - build.x - grid.pitchPt) < 0.01 && abs(sprint.y - build.y) < 0.01
            && abs(context.x - tool.x - grid.pitchPt) < 0.01 && abs(context.y - tool.y) < 0.01
            && abs(tool.y - build.y - grid.pitchPt) < 0.01 && abs(tool.x - build.x) < 0.01
            && abs(context.x - sprint.x) < 0.01 && abs(context.y - sprint.y - grid.pitchPt) < 0.01
        v.check(onPitch, "ui.json", "input.buttonGrid", "walk buttons must form a 2x2 grid on pitchPt")
        let nub = walk.stickNub
        if nub.restCentre.count == 2 {
            let x = nub.restCentre[0], y = nub.restCentre[1], radius = nub.ringRadius
            v.check(radius > 0 && x - radius >= 0 && y - radius >= 0
                        && x + radius <= ui.frameWidth && y + radius <= ui.frameHeight,
                    "ui.json", "walkModeHud.stickNub", "ring must lie inside the frame")
        } else {
            v.check(false, "ui.json", "walkModeHud.stickNub", "needs a rest centre [x, y] and a ring radius")
        }

        // buildings.json, tech.json
        for (i, building) in buildings.buildings.enumerated() {
            v.checkEnum(building.kind, enums.values("kind"), enumName: "kind", "buildings.json", "buildings[\(i)].kind")
            v.check(building.size.x > 0 && building.size.y > 0, "buildings.json", "buildings[\(i)].size", "size must be positive")
        }
        v.checkUnique(buildings.buildings.map(\.id), "buildings.json", "buildings")
        v.checkUnique(buildings.recipes.map(\.id), "buildings.json", "recipes")
        let techIDs = Set(tech.nodes.map(\.id))
        for (i, node) in tech.nodes.enumerated() {
            for (j, required) in node.requires.enumerated() {
                v.check(techIDs.contains(required), "tech.json", "nodes[\(i)].requires[\(j)]", "unknown tech node '\(required)'")
            }
        }

        // sim_profiles.json
        v.check(simProfiles.sim.walkTilesPerSec > 0, "sim_profiles.json", "sim.walkTilesPerSec", "must be > 0")
    }

    private static func isHexColour(_ text: String) -> Bool {
        guard text.count == 7, text.first == "#" else { return false }
        return text.dropFirst().allSatisfy(\.isHexDigit)
    }
}
