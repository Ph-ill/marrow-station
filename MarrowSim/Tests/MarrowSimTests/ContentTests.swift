import Foundation
import XCTest
@testable import MarrowSim

final class ContentLoadingTests: XCTestCase {
    func testShippedContentLoadsAndValidates() throws {
        let content = try Repo.content()
        XCTAssertEqual(content.map.width, 96)
        XCTAssertEqual(content.map.height, 96)
        XCTAssertEqual(content.events.cycle.phases.map(\.id), [.day, .dusk, .night, .dawn])
        XCTAssertEqual(content.quotas.quotas.count, 5)
        XCTAssertEqual(content.ui.camera.tilePt, 32)
        let ui = content.ui
        XCTAssertEqual(ui.minTouch, 56)
        XCTAssertEqual(ui.gutter, 8)
        XCTAssertEqual(ui.minLabelPt, 11)
        let grid = ui.input.buttonGrid
        XCTAssertEqual(grid.layout, "2x2, bottom-right")
        XCTAssertEqual(grid.buttons, ["context", "tool", "sprint", "build"])
        XCTAssertEqual(grid.buttonPt, 56)
        XCTAssertEqual(grid.knobPt, 64)
        XCTAssertEqual(grid.pitchPt, 68)
        XCTAssertEqual(grid.minGapPt, 8)
        XCTAssertEqual(ui.walkModeHud.buildButton, PointRect(x: 614, y: 231, width: 56, height: 56))
        XCTAssertEqual(ui.walkModeHud.sprintButton, PointRect(x: 682, y: 231, width: 56, height: 56))
        XCTAssertEqual(ui.walkModeHud.toolButton, PointRect(x: 614, y: 299, width: 56, height: 56))
        XCTAssertEqual(ui.walkModeHud.contextButton, PointRect(x: 682, y: 299, width: 56, height: 56))
        XCTAssertEqual(ui.walkModeHud.quotaCard, PointRect(x: 8, y: 8, width: 240, height: 114))
        XCTAssertEqual(ui.walkModeHud.powerCard, PointRect(x: 502, y: 8, width: 240, height: 114))
        XCTAssertEqual(ui.walkModeHud.stickZone, PointRect(x: 0, y: 130, width: 300, height: 239))
        XCTAssertEqual(ui.walkModeHud.mapButton, PointRect(x: 682, y: 130, width: 56, height: 56))
        XCTAssertEqual(ui.walkModeHud.stickNub.restCentre, [112, 288])
        XCTAssertEqual(ui.walkModeHud.stickNub.ringRadius, 46)
        XCTAssertEqual(ui.camera.projection, "top_down_three_quarter")
        XCTAssertTrue(ui.camera.spritesYSorted)
        XCTAssertTrue(ui.camera.tallSpritesOverhangUp)
        XCTAssertEqual(ui.camera.losGrid, "square")
        XCTAssertEqual(ui.vision.losHz, 10)
        XCTAssertEqual(ui.vision.coneSoftEdgeTiles, 0.6)
        XCTAssertEqual(ui.vision.cone.night.halfAngleDeg, 30)
        XCTAssertEqual(ui.vision.cone.night.radius, 6)
        XCTAssertEqual(ui.vision.memory.unseenColour, "#120809")
        XCTAssertEqual(ui.vision.lightLevels.lit, 0.5)
        XCTAssertEqual(ui.vision.perceptionTiles.lit, 12)
    }

    /// Every data/*.json ships and is decoded; a new data file must be added to `Content.fileNames`.
    func testLoaderCoversEveryDataFile() throws {
        let onDisk = try FileManager.default.contentsOfDirectory(atPath: Repo.data.path)
            .filter { $0.hasSuffix(".json") }
            .sorted()
        XCTAssertEqual(onDisk, Content.fileNames.sorted())
    }
}

final class ContentValidationTests: XCTestCase {
    private var files: [String: Data] = [:]

    override func setUpWithError() throws {
        files = try Repo.contentFiles()
        files["FactoryContent.json"] = try Data(contentsOf: Repo.root
            .appendingPathComponent("MarrowSim/Sources/MarrowSim/Content/FactoryContent.json"))
    }

    private func assertIssue(_ issues: [ContentIssue], file: String, path: String,
                             line: UInt = #line) {
        XCTAssertTrue(issues.contains { $0.file == file && $0.path == path },
                      "no issue at \(file) \(path); got \(issues)", line: line)
    }

    func testCascadeWarningAndVisitorEdgeToleranceMustBeUsable() throws {
        for warning in [0.0, 30.0] {
            let bad = try editing(files, "events.json") { json in
                setJSONValue(warning, at: ["lampCascade", "flickerSec"], in: &json)
            }
            assertIssue(loadIssues(bad), file: "events.json", path: "lampCascade.flickerSec")
        }
        for reach in [0.0, 0.5] {
            let bad = try editing(files, "events.json") { json in
                let events = json["events"] as! [[String: Any]]
                let index = events.firstIndex { $0["id"] as? String == "visitor" }!
                setJSONValue(reach, at: ["events", index, "act", "snuffEdgeToleranceTiles"], in: &json)
            }
            assertIssue(loadIssues(bad), file: "events.json", path: "events#visitor.act.snuffEdgeToleranceTiles")
        }
    }

    func testRelayTunablesRejectInvalidValuesAndImpossiblePlacement() throws {
        for (key, value) in [("repairSec", 0.0), ("blinkSec", 0.0), ("repairRangeTiles", 2.0),
                             ("failDowns", 0.0), ("minDistanceFromLightTiles", 999.0)] {
            let bad = try editing(files, "events.json") { json in
                setJSONValue(value, at: ["darkSlice", "relay", key], in: &json)
            }
            assertIssue(loadIssues(bad), file: "events.json", path: "darkSlice.relay.\(key)")
        }
    }

    func testFactoryRecipesDecodeTheirQuantitiesAndDurations() throws {
        let content = try Content.load(files: files)
        let plate = try XCTUnwrap(content.buildings.recipe("ferrite_plate"))
        XCTAssertEqual(plate.inputs, ["ferrite_ore": 1])
        XCTAssertEqual(plate.outputs, ["plate": 1])
        XCTAssertEqual(plate.seconds, 2)
        XCTAssertTrue(content.factory.items.contains("flare"))
    }

    func testUnknownRecipeItemsAndInvalidRatiosAreRejected() throws {
        let bad = try editing(files, "buildings.json") { json in
            setJSONValue(["unknown_ore": 1], at: ["recipes", 0, "in"], in: &json)
            setJSONValue(["plate": 0], at: ["recipes", 0, "out"], in: &json)
            setJSONValue(0, at: ["recipes", 0, "sec"], in: &json)
            setJSONValue(0, at: ["buildings", 0, "itemsPerTile"], in: &json)
            setJSONValue("missing", at: ["buildings", 4, "recipes", 0], in: &json)
        }
        let issues = loadIssues(bad)
        assertIssue(issues, file: "buildings.json", path: "recipes[0].in.unknown_ore")
        assertIssue(issues, file: "buildings.json", path: "recipes[0].out.plate")
        assertIssue(issues, file: "buildings.json", path: "recipes[0].sec")
        assertIssue(issues, file: "buildings.json", path: "buildings[0].itemsPerTile")
        assertIssue(issues, file: "buildings.json", path: "buildings[4].recipes")
    }

    func testEveryBuildingHasFourValidFacesAndRequiredConnections() throws {
        let bad = try editing(files, "FactoryContent.json") { json in
            setJSONValue(nil, at: ["faces", "drill"], in: &json)
            setJSONValue(nil, at: ["faces", "belt", "north"], in: &json)
            setJSONValue("sideways", at: ["faces", "smelter", "east"], in: &json)
        }
        let issues = loadIssues(bad)
        assertIssue(issues, file: "FactoryContent.json", path: "faces.drill")
        assertIssue(issues, file: "FactoryContent.json", path: "faces.belt")
        assertIssue(issues, file: "FactoryContent.json", path: "faces.belt.north")
        assertIssue(issues, file: "FactoryContent.json", path: "faces.smelter.east")
    }

    func testWrongTypeNamesFileAndPath() throws {
        let bad = try editing(files, "events.json") { setJSONValue("forty-five", at: ["cycle", "phases", 1, "sec"], in: &$0) }
        assertIssue(loadIssues(bad), file: "events.json", path: "cycle.phases[1].sec")
    }

    func testMissingKeyNamesFileAndPath() throws {
        let bad = try editing(files, "quotas.json") { setJSONValue(nil, at: ["quotas", 2, "scrip"], in: &$0) }
        assertIssue(loadIssues(bad), file: "quotas.json", path: "quotas[2].scrip")
    }

    func testUnknownPhaseIsRejected() throws {
        let bad = try editing(files, "events.json") { setJSONValue("twilight", at: ["cycle", "phases", 1, "id"], in: &$0) }
        assertIssue(loadIssues(bad), file: "events.json", path: "cycle.phases[1].id")
    }

    func testPhaseLengthMustBePositive() throws {
        let bad = try editing(files, "events.json") { setJSONValue(0, at: ["cycle", "phases", 2, "sec"], in: &$0) }
        let issues = loadIssues(bad)
        assertIssue(issues, file: "events.json", path: "cycle.phases[2].sec")
        XCTAssertTrue(issues.first?.description.hasPrefix("events.json: cycle.phases[2].sec: ") ?? false, "\(issues)")
    }

    func testPhaseOrderIsEnforced() throws {
        let bad = try editing(files, "events.json") { json in
            setJSONValue([["id": "day", "sec": 330], ["id": "night", "sec": 180], ["id": "dusk", "sec": 45], ["id": "dawn", "sec": 45]],
                     at: ["cycle", "phases"], in: &json)
        }
        assertIssue(loadIssues(bad), file: "events.json", path: "cycle.phases")
    }

    func testAttentionTiersMustAscend() throws {
        let bad = try editing(files, "events.json") { setJSONValue(10, at: ["attention", "tiers", "restless"], in: &$0) }
        assertIssue(loadIssues(bad), file: "events.json", path: "attention.tiers.restless")
    }

    func testUnknownQuotaCargoIsRejected() throws {
        let bad = try editing(files, "quotas.json") { setJSONValue(5, at: ["quotas", 0, "items", "teeth"], in: &$0) }
        assertIssue(loadIssues(bad), file: "quotas.json", path: "quotas[0].items.teeth")
    }

    func testZoneOutsideMapIsRejected() throws {
        let bad = try editing(files, "map.json") { setJSONValue([90, 0, 10, 10], at: ["zones", 0, "rect"], in: &$0) }
        assertIssue(loadIssues(bad), file: "map.json", path: "zones[0].rect")
    }

    func testNegativeMapSeedIsRejected() throws {
        let bad = try editing(files, "map.json") { setJSONValue(-1, at: ["seed"], in: &$0) }
        assertIssue(loadIssues(bad), file: "map.json", path: "seed")
    }

    func testHatchFootprintsMustFitAtBothAnchors() throws {
        for (anchor, point) in [("hatchA", [95, 50]), ("hatchB", [50, 95])] {
            let bad = try editing(files, "map.json") { setJSONValue(point, at: ["anchors", anchor], in: &$0) }
            assertIssue(loadIssues(bad), file: "map.json", path: "anchors.\(anchor)")
        }
    }

    func testMalformedRectNamesPath() throws {
        let bad = try editing(files, "map.json") { setJSONValue([1, 2, 3], at: ["rock", 4, "rect"], in: &$0) }
        assertIssue(loadIssues(bad), file: "map.json", path: "rock[4].rect")
    }

    func testStickZoneMustFitFrame() throws {
        let bad = try editing(files, "ui.json") { setJSONValue([0, 64, 900, 305], at: ["walkModeHud", "stickZone"], in: &$0) }
        assertIssue(loadIssues(bad), file: "ui.json", path: "walkModeHud.stickZone")
    }

    func testWalkGridPitchIsEnforced() throws {
        let bad = try editing(files, "ui.json") { setJSONValue([640, 231, 56, 56], at: ["walkModeHud", "sprintButton"], in: &$0) }
        assertIssue(loadIssues(bad), file: "ui.json", path: "input.buttonGrid")
    }

    func testUnknownTechRequirementIsRejected() throws {
        let bad = try editing(files, "tech.json") { setJSONValue(["concern.nothing"], at: ["nodes", 0, "requires"], in: &$0) }
        assertIssue(loadIssues(bad), file: "tech.json", path: "nodes[0].requires[0]")
    }

    func testMissingFileIsNamed() throws {
        var bad = files
        bad["ui.json"] = nil
        assertIssue(loadIssues(bad), file: "ui.json", path: "")
    }

    func testSyntaxErrorIsNamed() throws {
        var bad = files
        bad["map.json"] = Data("{\"size\": [96, 96],".utf8)
        XCTAssertTrue(loadIssues(bad).contains { $0.file == "map.json" })
    }

    func testIssuesFromSeveralFilesAreReportedTogether() throws {
        var bad = try editing(files, "events.json") { setJSONValue(-1, at: ["cycle", "phases", 0, "sec"], in: &$0) }
        bad = try editing(bad, "quotas.json") { setJSONValue(0.5, at: ["hatch", "nightPayMult"], in: &$0) }
        let issues = loadIssues(bad)
        assertIssue(issues, file: "events.json", path: "cycle.phases[0].sec")
        assertIssue(issues, file: "quotas.json", path: "hatch.nightPayMult")
    }
}
