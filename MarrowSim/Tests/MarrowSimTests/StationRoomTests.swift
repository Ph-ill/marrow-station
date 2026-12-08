import XCTest
@testable import MarrowSim

final class StationRoomTests: XCTestCase {
    func testAuthoredRoomDrivesGroundCollisionAndVision() throws {
        let content = try Repo.content()
        let sim = DarkSlice(content: content)
        let room = content.map.stationRoom
        var walkable = 0
        for (row, cells) in room.rows.enumerated() {
            for (column, cell) in cells.enumerated() {
                let x = room.rect.x + column, y = room.rect.y + row
                XCTAssertEqual(sim.grid.isWalkable(x: x, y: y), cell != "#", "movement at \(x),\(y)")
                XCTAssertEqual(sim.field.isBlocked(x: x, y: y), cell == "#", "vision at \(x),\(y)")
                XCTAssertEqual(sim.ground(x: x, y: y), cell == "#" ? .wall : cell == "H" ? .hold : .plating)
                if cell != "#" { walkable += 1 }
            }
        }
        XCTAssertEqual(walkable, 572, "prototype preserves the dark slice footprint")
        XCTAssertTrue(sim.field.hasLineOfSight(fromX: 50, fromY: 62, toX: 50, toY: 65), "open Hold door")
        XCTAssertFalse(sim.field.hasLineOfSight(fromX: 46, fromY: 62, toX: 46, toY: 65), "bulkhead beside door")
    }

    func testMalformedExportIsRejectedBeforeSimulation() throws {
        let files = try editing(Repo.contentFiles(), "map.json") { map in
            map["stationRoom"] = ["rect": [26, 46, 49, 26], "rows": ["?"]]
        }
        XCTAssertThrowsError(try Content.load(files: files))
    }
}
