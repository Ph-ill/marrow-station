import XCTest
@testable import MarrowSim

final class DarkSliceLightTests: XCTestCase {
    func testEveryLampSubsetMatchesDirectLight() throws {
        var sim = DarkSlice(content: try Repo.content())
        let width = sim.grid.width, height = sim.grid.height
        var direct = VisionField(width: width, height: height)
        for y in 0..<height {
            for x in 0..<width {
                direct.setBlocked(sim.field.isBlocked(x: x, y: y), x: x, y: y)
            }
        }
        let lamps = sim.lamps, sources = sim.lightSources
        let day = sim.ambient
        let candidates = sim.relayCandidates()
        for mask in 0..<(1 << lamps.count) {
            var line = lamps
            for i in line.indices { line[i].severed = mask & (1 << i) != 0 }
            sim.lamps = line
            let active = sources.indices.filter { !line[$0].severed }.map { sources[$0] }
            XCTAssertEqual(sim.lightSources, active)
            XCTAssertEqual(sim.field, direct)
            XCTAssertEqual(sim.relayCandidates(), candidates)
            for ambient in [0, day * (1 - 0.3), day * 0.25, day] {
                for y in 0..<height {
                    for x in 0..<width {
                        let expected = direct.light(x: x, y: y, lamps: active, ambient: ambient)
                        let actual = sim.field.activeLight(x: x, y: y, ambient: ambient)
                        XCTAssertEqual(actual, expected, "mask \(mask) tile (\(x), \(y)) ambient \(ambient)")
                        XCTAssertEqual(actual.bitPattern, expected.bitPattern)
                    }
                }
            }
        }
    }

    func testFullLengthCycleRestartAndCopy() throws {
        let content = try Repo.content()
        var sim = DarkSlice(content: content, shortCycle: false)
        let original = sim
        sim.sever(0, snuffed: true)
        XCTAssertEqual(sim.light(at: sim.player), sim.ambient)
        XCTAssertEqual(original.light(at: original.player), 1)
        sim = DarkSlice(content: content, shortCycle: false)
        XCTAssertEqual(sim.light(at: sim.player), 1)
        XCTAssertEqual(sim.stateHash, original.stateHash)
    }

    func testWindowAndBlockerChanges() throws {
        let sim = DarkSlice(content: try Repo.content())
        var field = sim.field
        func window(_ field: VisionField) -> [UInt8] {
            field.windowBytes(originX: 30, originY: 50, tilesWide: 40, tilesHigh: 16,
                              viewerX: 38, viewerY: 56, lamps: sim.lightSources, ambient: 0.2)
        }
        field.setBlocked(false, x: 38, y: 56)
        XCTAssertNil(field.cachedSources)
        XCTAssertEqual(window(sim.field), window(field))
        field = sim.field
        field.setBlocked(true, x: 37, y: 56)
        XCTAssertEqual(field.light(x: 36, y: 56, lamps: sim.lightSources, ambient: 0), 0)
        XCTAssertEqual(sim.field.light(x: 36, y: 56, lamps: sim.lightSources, ambient: 0), 1)
        XCTAssertEqual(sim.field.light(x: 40, y: 56, lamps: [], ambient: 0), 0)
    }
}
