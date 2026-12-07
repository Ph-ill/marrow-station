import Foundation

/// A tile coordinate decoded from a JSON `[x, y]` pair. Map coordinates: x right, y down, origin top-left.
public struct TilePoint: Equatable, Hashable, Sendable, Decodable {
    public var x: Int
    public var y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let values = try container.decode([Int].self)
        guard values.count == 2 else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "expected [x, y], got \(values.count) values")
        }
        self.init(x: values[0], y: values[1])
    }
}

/// A tile rectangle decoded from a JSON `[x, y, w, h]` array.
public struct TileRect: Equatable, Sendable, Decodable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(origin: TilePoint, size: TilePoint) {
        self.init(x: origin.x, y: origin.y, width: size.x, height: size.y)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let values = try container.decode([Int].self)
        guard values.count == 4 else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "expected [x, y, w, h], got \(values.count) values")
        }
        self.init(x: values[0], y: values[1], width: values[2], height: values[3])
    }

    public func contains(x px: Int, y py: Int) -> Bool {
        px >= x && px < x + width && py >= y && py < y + height
    }

    func isInside(width w: Int, height h: Int) -> Bool {
        x >= 0 && y >= 0 && width > 0 && height > 0 && x + width <= w && y + height <= h
    }
}

/// A rectangle in UI points decoded from a JSON `[x, y, w, h]` array (`ui.json` HUD rects).
public struct PointRect: Equatable, Sendable, Decodable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let values = try container.decode([Double].self)
        guard values.count == 4 else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "expected [x, y, w, h], got \(values.count) values")
        }
        self.init(x: values[0], y: values[1], width: values[2], height: values[3])
    }
}
