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
    }

    private func assertIssue(_ issues: [ContentIssue], file: String, path: String,
                             line: UInt = #line) {
        XCTAssertTrue(issues.contains { $0.file == file && $0.path == path },
                      "no issue at \(file) \(path); got \(issues)", line: line)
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
