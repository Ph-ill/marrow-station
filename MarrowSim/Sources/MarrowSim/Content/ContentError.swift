import Foundation

/// One problem found while loading Content, located by file and JSON path (e.g. `events.json`, `cycle.phases[1].sec`).
public struct ContentIssue: Equatable, Sendable, CustomStringConvertible {
    public let file: String
    public let path: String
    public let message: String

    public init(file: String, path: String, message: String) {
        self.file = file
        self.path = path
        self.message = message
    }

    public var description: String {
        path.isEmpty ? "\(file): \(message)" : "\(file): \(path): \(message)"
    }
}

/// Thrown by `Content.load` with every issue found, not just the first.
public struct ContentError: Error, Equatable, Sendable, CustomStringConvertible, LocalizedError {
    public let issues: [ContentIssue]

    public init(issues: [ContentIssue]) {
        self.issues = issues
    }

    public var description: String {
        let header = "Content failed validation (\(issues.count) issue\(issues.count == 1 ? "" : "s")):"
        return ([header] + issues.map { "  " + $0.description }).joined(separator: "\n")
    }

    public var errorDescription: String? { description }
}

extension Array where Element == CodingKey {
    /// `cycle.phases[1].sec` style path. Foundation names array keys "Index N".
    var dottedPath: String {
        var path = ""
        for key in self {
            if let index = key.intValue, key.stringValue == "Index \(index)" {
                path += "[\(index)]"
            } else {
                path += path.isEmpty ? key.stringValue : ".\(key.stringValue)"
            }
        }
        return path
    }
}

extension ContentIssue {
    static func decoding(file: String, error: Error) -> ContentIssue {
        switch error {
        case DecodingError.typeMismatch(let type, let context):
            return ContentIssue(file: file, path: context.codingPath.dottedPath,
                                message: "expected \(type) (\(context.debugDescription))")
        case DecodingError.valueNotFound(let type, let context):
            return ContentIssue(file: file, path: context.codingPath.dottedPath,
                                message: "missing value, expected \(type)")
        case DecodingError.keyNotFound(let key, let context):
            return ContentIssue(file: file, path: (context.codingPath + [key]).dottedPath,
                                message: "required key is missing")
        case DecodingError.dataCorrupted(let context):
            let underlying = (context.underlyingError as NSError?).map { " (\($0.localizedDescription))" } ?? ""
            return ContentIssue(file: file, path: context.codingPath.dottedPath,
                                message: context.debugDescription + underlying)
        default:
            return ContentIssue(file: file, path: "", message: String(describing: error))
        }
    }
}
