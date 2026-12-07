import SpriteKit

/// The locked 24-colour palette from `docs/art/palette.hex` (bundled as `palette.hex`).
/// Placeholder art may only use these names, so swapping in real art never surprises the look.
struct Palette {
    struct RGB: Equatable {
        let r: UInt8
        let g: UInt8
        let b: UInt8
    }

    struct LoadError: Error, CustomStringConvertible {
        let description: String
    }

    let entries: [String: RGB]

    static func load(bundle: Bundle = .main, requiring names: [String]) throws -> Palette {
        guard let url = bundle.url(forResource: "palette", withExtension: "hex") else {
            throw LoadError(description: "palette.hex is missing from the app bundle")
        }
        let palette = Palette(entries: parse(try String(contentsOf: url, encoding: .utf8)))
        let missing = names.filter { palette.entries[$0] == nil }
        if !missing.isEmpty {
            throw LoadError(description: "palette.hex has no colour named \(missing.joined(separator: ", "))")
        }
        return palette
    }

    /// Lines look like `#120809 void`; `#` followed by a space starts a comment.
    static func parse(_ text: String) -> [String: RGB] {
        var entries: [String: RGB] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            guard parts.count >= 2, parts[0].count == 7, parts[0].first == "#",
                  let value = UInt32(parts[0].dropFirst(), radix: 16) else { continue }
            entries[String(parts[1])] = RGB(r: UInt8(value >> 16 & 0xFF), g: UInt8(value >> 8 & 0xFF), b: UInt8(value & 0xFF))
        }
        return entries
    }

    func rgb(_ name: String) -> RGB {
        entries[name] ?? RGB(r: 255, g: 0, b: 255)
    }

    func color(_ name: String, alpha: CGFloat = 1) -> SKColor {
        let c = rgb(name)
        return SKColor(red: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: alpha)
    }
}
