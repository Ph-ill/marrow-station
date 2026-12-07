import MarrowSim
import SpriteKit

/// Placeholder ground: one flat palette colour per zone, terrain or map feature, drawn as a single
/// `SKTileMapNode` on the square `ui.camera.tilePt` grid with nearest-neighbour textures.
enum TileLayer {
    static let gridLineColour = "ink"

    static let zoneColours: [String: String] = [
        "open": "flesh",
        "core": "bruise",
        "fat_fields": "rust",
        "ribs": "marrow",
        "deep_rim": "rock_shadow",
        "weeping": "vein",
        "shallows_a": "cartilage",
        "shallows_b": "cartilage",
    ]

    static let terrainColours: [Terrain: String] = [
        .rock: "rock",
        .impassable: "void",
    ]

    static let featureColours: [TileFeature: String] = [
        .ferriteOre: "steel",
        .calcite: "bone",
        .tallow: "tallow",
        .hab: "steel_hi",
        .hatch: "sodium",
        .gland: "pulse",
    ]

    static var paletteNames: [String] {
        [gridLineColour] + Array(zoneColours.values) + Array(terrainColours.values) + Array(featureColours.values)
    }

    /// Column c, row r covers [c, c+1) × [r, r+1) tiles from the node origin; map row y is drawn at row height-1-y.
    static func make(grid: TileGrid, palette: Palette, tilePt: CGFloat, window: (x: Int, y: Int, width: Int, height: Int)? = nil) -> SKTileMapNode {
        var groups: [String: SKTileGroup] = [:]
        func group(_ colour: String) -> SKTileGroup {
            if let existing = groups[colour] { return existing }
            let definition = SKTileDefinition(texture: texture(fill: palette.rgb(colour), line: palette.rgb(gridLineColour)),
                                              size: CGSize(width: tilePt, height: tilePt))
            let made = SKTileGroup(tileDefinition: definition)
            made.name = colour
            groups[colour] = made
            return made
        }

        func colour(x: Int, y: Int) -> String {
            let feature = grid.feature(x: x, y: y)
            if let name = featureColours[feature] { return name }
            if let name = terrainColours[grid.terrain(x: x, y: y)] { return name }
            return zoneColours[grid.zone(x: x, y: y)] ?? "flesh"
        }

        let ox = window?.x ?? 0, oy = window?.y ?? 0
        let width = window?.width ?? grid.width, height = window?.height ?? grid.height
        var colours = Array(repeating: "void", count: width * height)
        for y in 0..<height {
            for x in 0..<width where grid.contains(x: ox + x, y: oy + y) {
                colours[y * width + x] = colour(x: ox + x, y: oy + y)
            }
        }
        for name in Set(colours) { _ = group(name) }
        let tileSet = SKTileSet(tileGroups: Array(groups.values))
        let map = SKTileMapNode(tileSet: tileSet, columns: width, rows: height,
                                tileSize: CGSize(width: tilePt, height: tilePt))
        map.anchorPoint = .zero
        map.position = CGPoint(x: CGFloat(ox) * tilePt, y: CGFloat(grid.height - oy - height) * tilePt)
        for y in 0..<height {
            for x in 0..<width {
                map.setTileGroup(groups[colours[y * width + x]], forColumn: x, row: height - 1 - y)
            }
        }
        return map
    }

    /// A 32×32 px flat tile with a 1 px grid line on two edges, so adjacent tiles read as a grid.
    private static func texture(fill: Palette.RGB, line: Palette.RGB) -> SKTexture {
        let side = 32
        var bytes = [UInt8](repeating: 255, count: side * side * 4)
        for py in 0..<side {
            for px in 0..<side {
                let c = (px == 0 || py == 0) ? line : fill
                let i = (py * side + px) * 4
                bytes[i] = c.r
                bytes[i + 1] = c.g
                bytes[i + 2] = c.b
            }
        }
        let texture = SKTexture(data: Data(bytes), size: CGSize(width: side, height: side))
        texture.filteringMode = .nearest
        return texture
    }
}
