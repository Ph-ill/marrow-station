/// Shared perception rule used by memory generation; the fragment shader repeats it.
public enum VisionRules {
    public static func perceived(light: Double, distance: Double, los: Bool, tuning: UIFile.Vision) -> Bool {
        let radius = light >= tuning.lightLevels.lit ? tuning.perceptionTiles.lit
            : light >= tuning.lightLevels.dim ? tuning.perceptionTiles.dim : tuning.perceptionTiles.dark
        return los && distance <= radius
    }

    /// CPU reference for the shader's continuous lamp/cone brightness blend.
    public static func brightness(light: Double, cone: Double, coneBrightness: Double = 0.85) -> Double {
        light + (max(light, coneBrightness) - light) * cone
    }
}

/// SpriteKit supplies total tightly packed RGBA byte count, never a per-row stride.
public enum VisionTextureCopy {
    @discardableResult
    public static func copy(_ bytes: [UInt8], to pointer: UnsafeMutableRawPointer?, length: Int) -> Bool {
        guard let pointer, length >= bytes.count, !bytes.isEmpty else { return false }
        bytes.withUnsafeBytes { source in
            pointer.copyMemory(from: source.baseAddress!, byteCount: bytes.count)
        }
        return true
    }
}
