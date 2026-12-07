import Foundation
import XCTest
@testable import MarrowSim

/// Tests read the repo's `data/` directly (the same files the app bundles), so there is no copy to drift.
enum Repo {
    static let root: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // MarrowSimTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // MarrowSim
        .deletingLastPathComponent() // repo root

    static let data = root.appendingPathComponent("data")

    static func text(_ name: String) throws -> String {
        try String(contentsOf: data.appendingPathComponent(name), encoding: .utf8)
    }

    static func contentFiles() throws -> [String: Data] {
        var files: [String: Data] = [:]
        for name in Content.fileNames {
            files[name] = try Data(contentsOf: data.appendingPathComponent(name))
        }
        return files
    }

    static func content() throws -> Content {
        try Content.load(from: data)
    }
}

/// Edits one JSON file in an in-memory content set, for negative validation tests.
func editing(_ files: [String: Data], _ name: String, _ edit: (inout [String: Any]) throws -> Void) throws -> [String: Data] {
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(files[name])) as? [String: Any])
    try edit(&json)
    var copy = files
    copy[name] = try JSONSerialization.data(withJSONObject: json)
    return copy
}

/// Sets a value at a path like ["cycle", "phases", 1, "sec"]. A nil value removes the key.
func setJSONValue(_ value: Any?, at path: [Any], in object: inout [String: Any]) {
    func set(_ node: Any, _ path: ArraySlice<Any>) -> Any? {
        guard let head = path.first else { return value }
        if let key = head as? String, var dict = node as? [String: Any] {
            let child = dict[key] ?? [String: Any]()
            dict[key] = path.count == 1 ? value : set(child, path.dropFirst())
            return dict
        }
        if let index = head as? Int, var array = node as? [Any] {
            array[index] = path.count == 1 ? value as Any : set(array[index], path.dropFirst()) as Any
            return array
        }
        return node
    }
    object = set(object, path[...]) as? [String: Any] ?? object
}

/// Loads content expecting failure and returns the issues.
func loadIssues(_ files: [String: Data], file: StaticString = #filePath, line: UInt = #line) -> [ContentIssue] {
    do {
        _ = try Content.load(files: files)
        XCTFail("expected content validation to fail", file: file, line: line)
        return []
    } catch let error as ContentError {
        return error.issues
    } catch {
        XCTFail("unexpected error \(error)", file: file, line: line)
        return []
    }
}
