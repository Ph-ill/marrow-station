import MarrowSim
import MSKTiled
import SpriteKit

/// MSKTiled supplies tile nodes only. Our existing scene owns input, camera and lighting.
/// The authoring TSX is embedded offline because the pinned parser cannot resolve external TSX.
enum StationRoomLayer {
    @MainActor
    static func make(room: MapFile.StationRoom, tilePt: CGFloat) -> SKNode {
        precondition(Bundle.main.url(forResource: "station", withExtension: "png") != nil,
                     "station.png must be bundled")
        let parser = MSKTiledMapParser()
        parser.loadTilemap(filename: "station-runtime")
        precondition(parser.isParserReady, "station-runtime.tmx must be bundled")
        let parsed = parser.getTileMapNodes()
        let layers = parsed.layers
        precondition(Set(layers.compactMap(\.name)) == Set(["Structure", "Fixtures", "Simulation"]),
                     "station Tiled layers missing")
        let root = SKNode()
        root.name = "Tiled station"
        // Tile map anchors are explicit: Tiled's top-left origin maps to the sim's global grid.
        // The renderer receives arena height separately through the existing vision material.
        for layer in layers {
            precondition(layer.numberOfColumns == room.rect.width && layer.numberOfRows == room.rect.height,
                         "Tiled and canonical JSON dimensions disagree")
            layer.anchorPoint = .zero
            layer.tileSet.tileGroups.forEach { group in
                group.rules.forEach { rule in
                    rule.tileDefinitions.forEach { definition in
                        definition.textures.forEach { $0.filteringMode = .nearest }
                        // MSKTiled expands tiles by 1% to hide seams. Exact cell bounds keep the
                        // visible wall face inside the cell that blocks movement and vision.
                        definition.size = CGSize(width: 32, height: 32)
                    }
                }
            }
            for y in 0..<room.rect.height {
                let cells = Array(room.rows[y])
                for x in 0..<room.rect.width {
                    let definition = layer.tileDefinition(atColumn: x, row: room.rect.height - 1 - y)
                    if layer.name == "Simulation" {
                        let expected = cells[x] == "#" ? "wall" : cells[x] == "H" ? "hold" : "plating"
                        precondition(definition?.userData?["ground"] as? String == expected,
                                     "Tiled and simulation ground disagree at \(x),\(y)")
                    } else if let definition {
                        precondition((definition.userData?["blocked"] as? Bool == true) == (cells[x] == "#"),
                                     "visible station collision disagrees at \(x),\(y)")
                    }
                }
            }
            if layer.name == "Simulation" { continue }
            layer.zPosition = layer.name == "Structure" ? 0 : 1
            root.addChild(layer)
        }
        root.setScale(tilePt / 32)
        logLine("station Tiled PASS: \(room.rect.width)x\(room.rect.height), MSKTiled layers and collision match JSON")
        return root
    }
}
