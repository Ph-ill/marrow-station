import Foundation

// Codable mirrors of data/*.json. Only the fields the game reads today are decoded; unknown keys are ignored,
// so the data can grow ahead of the code. Planet-side numbers (Attention, intrusion pools) stay internal:
// the app sees the planet only through `PlanetSigns`.

public enum Phase: String, CaseIterable, Sendable, Decodable {
    case day, dusk, night, dawn
}

// MARK: events.json

public struct EventsFile: Decodable, Sendable {
    public struct Cycle: Decodable, Sendable {
        public let phases: [PhaseSpec]
    }

    public struct PhaseSpec: Decodable, Sendable, Equatable {
        public let id: Phase
        public let sec: Double
    }

    struct AttentionSpec: Decodable, Sendable {
        let tiers: [String: Double]
    }

    struct Hold: Decodable, Sendable {
        let telegraphSec, toHurtSec, toBleedingSec, toDownSec, resetSec: Double
    }
    struct Cascade: Decodable, Sendable { let everySec, flickerSec: Double }
    struct Encounter: Decodable, Sendable {
        struct Act: Decodable, Sendable {
            let stepTiles, stepEverySecUnwatched, snuffEverySecUnwatched: Double?
            let snuffRadius, snuffEdgeToleranceTiles, reachDistance, timeoutSec: Double?
        }
        let id: String
        let act: Act
    }
    public struct DarkSliceSpec: Decodable, Sendable {
        public struct Relay: Decodable, Sendable {
            public let repairSec, repairRangeTiles, blinkSec: Double
            /// Shortest walkable route from the fully working lamp line's lit/dim footprint.
            public let minDistanceFromLightTiles: Int
            public let failDowns: Int
        }
        public let relay: Relay
    }
    public let darkSlice: DarkSliceSpec
    struct Down: Decodable, Sendable { let wakeAfterSec: Double }
    let down: Down
    let hold: Hold
    let lampCascade: Cascade
    let events: [Encounter]
    public let cycle: Cycle
    let attention: AttentionSpec
}

// MARK: quotas.json

public struct QuotasFile: Decodable, Sendable {
    public struct Quota: Decodable, Sendable, Equatable {
        public let cycle: Int
        public let items: [String: Int]
        public let scrip: Int
        public let hatch: String
        public let note: String
    }

    public struct Hatch: Decodable, Sendable, Equatable {
        public let openPhases: [Phase]
        public let nightPayPhases: [Phase]
        public let nightPayMult: Double
        public let itemsPerSec: Double
    }

    public let quotas: [Quota]
    public let hatch: Hatch
}

// MARK: map.json

public struct MapFile: Decodable, Sendable {
    /// Offline export of Art/station/station.tmx; # blocks movement and vision, H is Hold.
    public struct StationRoom: Decodable, Sendable {
        public let rect: TileRect
        public let rows: [String]
    }
    public let stationRoom: StationRoom

    public struct Zone: Decodable, Sendable {
        public let id: String
        public let rect: TileRect
        public let ambientDay: Double
    }

    public struct DefaultZone: Decodable, Sendable {
        public let id: String
        public let ambientDay: Double
    }

    public struct Area: Decodable, Sendable {
        public let id: String?
        public let rect: TileRect
    }

    public struct Spot: Decodable, Sendable {
        public let id: String
        public let resource: String
        public let pos: TilePoint
        public let perTile: Int
    }

    public struct Hab: Decodable, Sendable {
        public let pos: TilePoint
        public let size: TilePoint
        public let door: TilePoint
    }

    public struct Footprint: Decodable, Sendable {
        public let pos: TilePoint
        public let size: TilePoint
    }

    public struct Anchors: Decodable, Sendable {
        public let hab: Hab
        public let hatchA: TilePoint
        public let hatchB: TilePoint
        public let gland: Footprint
    }

    public let size: TilePoint
    public let seed: Int
    public let defaultZone: DefaultZone
    public let zones: [Zone]
    public let impassable: [Area]
    public let rock: [Area]
    public let spots: [Spot]
    public let anchors: Anchors

    public var width: Int { size.x }
    public var height: Int { size.y }
}

// MARK: ui.json

public struct UIFile: Decodable, Sendable {
    public struct Camera: Decodable, Sendable {
        public struct WalkZoom: Decodable, Sendable {
            public let day: Double
            public let night: Double
        }

        public let tilePt: Double
        public let smoothingSec: Double
        public let walkZoom: WalkZoom
        /// `top_down_three_quarter`: square grid, sprites overhang up, y-sorted (§11.1, §15.2).
        public let projection: String
        public let spritesYSorted: Bool
        public let tallSpritesOverhangUp: Bool
        public let losGrid: String
    }

    public struct Vision: Decodable, Sendable {
        public struct Tiles: Decodable, Sendable {
            public let lit: Double
            public let dim: Double
            public let dark: Double
        }

        public struct Wedge: Decodable, Sendable {
            public let halfAngleDeg: Double
            public let radius: Double

            public var halfAngle: Double { halfAngleDeg * Double.pi / 180 }
        }

        public struct Cone: Decodable, Sendable {
            public let day: Wedge
            public let night: Wedge
        }

        public struct Memory: Decodable, Sendable {
            public let brightness: Double
            public let desaturate: Double
            public let unseenColour: String
        }

        public struct LightLevels: Decodable, Sendable {
            public let lit: Double
            public let dim: Double
        }

        public let perceptionTiles: Tiles
        public let cone: Cone
        public let coneSoftEdgeTiles: Double
        public let losHz: Double
        public let memory: Memory
        public let lightLevels: LightLevels
    }

    public struct Input: Decodable, Sendable {
        /// Walk-mode Context, Tool, Sprint and Build, laid out as a 2 x 2 grid.
        public struct ButtonGrid: Decodable, Sendable {
            public let layout: String
            public let buttons: [String]
            public let buttonPt: Double
            public let knobPt: Double
            public let pitchPt: Double
            public let minGapPt: Double
        }

        public let stickZoneFraction: Double
        public let buttonGrid: ButtonGrid
    }

    public struct WalkModeHud: Decodable, Sendable {
        public struct StickNub: Decodable, Sendable {
            public let restCentre: [Double]
            public let ringRadius: Double
        }

        public let quotaCard: PointRect
        public let powerCard: PointRect
        public let tickerStrip: PointRect
        public let mapButton: PointRect
        public let stickZone: PointRect
        public let contextPrompt: PointRect
        public let contextButton: PointRect
        public let toolButton: PointRect
        public let sprintButton: PointRect
        public let buildButton: PointRect
        public let stickNub: StickNub
    }

    /// The reference frame (iPhone 12 landscape after safe areas) that every HUD rect is laid out in.
    public let frame: [Double]
    public let minTouch: Double
    public let gutter: Double
    public let minLabelPt: Double
    public let camera: Camera
    public let vision: Vision
    public let input: Input
    public let walkModeHud: WalkModeHud

    public var frameWidth: Double { frame.first ?? 0 }
    public var frameHeight: Double { frame.count > 1 ? frame[1] : 0 }
}

// MARK: buildings.json

public struct BuildingsFile: Decodable, Sendable {
    public struct Building: Decodable, Sendable {
        public let id: String
        public let kind: String
        public let lightRadius: Double?
        public let litWithin: Double?
        public let edgeLight: Double?
        struct Repair: Decodable, Sendable { let sec: Double }
        let repair: Repair?
        public let size: TilePoint
        public let speedTilesPerSec: Double?
        public let itemsPerTile: Int?
        public let rate: Double?
        public let validOn: [String]?
        public let recipes: [String]?
        public let unpowered: Unpowered?

        public struct Unpowered: Decodable, Sendable {
            public let speedMult: Double
        }
    }

    public struct Recipe: Decodable, Sendable {
        public let id: String
        public let inputs: [String: Int]
        public let outputs: [String: Int]
        public let seconds: Double

        enum CodingKeys: String, CodingKey {
            case id, inputs = "in", outputs = "out", seconds = "sec"
        }
    }

    public let buildings: [Building]
    public let recipes: [Recipe]

    public func building(_ id: String) -> Building? {
        buildings.first { $0.id == id }
    }

    public func recipe(_ id: String) -> Recipe? {
        recipes.first { $0.id == id }
    }
}

/// Factory-specific catalog and unrotated face layouts. The original game data does not yet
/// specify these; the package supplies them as content until they move into buildings.json.
public struct FactoryContent: Decodable, Sendable {
    public let items: [String]
    public let faces: [String: [String: String]]
}

// MARK: tech.json

public struct TechFile: Decodable, Sendable {
    public struct Node: Decodable, Sendable {
        public let id: String
        public let requires: [String]
    }

    public let nodes: [Node]
}

// MARK: text.json

public struct TextFile: Decodable, Sendable {
    struct IntrusionPools: Decodable, Sendable {
        let dormant: [String]
        let stirring: [String]
        let restless: [String]
        let roused: [String]
    }

    public let quota: [String: String]
    let intrusion: IntrusionPools
}

// MARK: sim_profiles.json

/// Harness behaviour assumptions. The app borrows `walkTilesPerSec` as a placeholder walk speed.
public struct SimProfilesFile: Decodable, Sendable {
    public struct Sim: Decodable, Sendable {
        public let walkTilesPerSec: Double
        public let seeds: [Int]
    }

    public let sim: Sim
}

// MARK: schema.json

public struct SchemaFile: Decodable, Sendable {
    public let enums: [String: [String]]

    public func values(_ name: String) -> [String] {
        enums[name] ?? []
    }
}
