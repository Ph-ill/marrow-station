import SpriteKit
import UIKit

/// Placeholder pixel art for the M0.5 dark slice (Art/placeholder/*.png, bundled at the bundle root).
/// Frames are full, untrimmed canvases with the feet/base on the bottom row, so a bottom-centre
/// anchor puts the footprint where the node is. Every texture uses nearest-neighbour filtering.
struct SpriteFrame {
    let texture: SKTexture
    /// Source alpha spans for the vision foot mask, decoded on the CPU from the PNG (no GPU readback).
    let foot: VisionFootMask.Image
}

/// Four-way facing in map axes (x right, y down).
enum Facing: String, CaseIterable {
    case south = "s", east = "e", north = "n", west = "w"

    /// Dominant axis of a direction vector in map axes; nil when the vector is ~zero.
    static func from(dx: Double, dy: Double) -> Facing? {
        guard abs(dx) > 0.01 || abs(dy) > 0.01 else { return nil }
        if abs(dx) >= abs(dy) { return dx > 0 ? .east : .west }
        return dy > 0 ? .south : .north
    }
}

enum PlaceholderArt {
    /// Loads `<name>.png`; nil if the file is missing or undecodable (callers keep their rectangle).
    static func frame(_ name: String, bundle: Bundle = .main) -> SpriteFrame? {
        guard let url = bundle.url(forResource: name, withExtension: "png"),
              let image = UIImage(contentsOfFile: url.path), let cg = image.cgImage else { return nil }
        let width = cg.width, height = cg.height
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = rgba.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        // Art alpha is 0 or 255, so premultiplication does not change the RGB values.
        let texture = SKTexture(cgImage: cg)
        texture.filteringMode = .nearest
        return SpriteFrame(texture: texture, foot: VisionFootMask.Image(texture: texture, width: width, height: height, rgba: rgba))
    }

    /// Frames named `<prefix>_<clip>_<facing>_<NN>.png`, in order, stopping at the first missing index.
    static func clip(_ prefix: String, _ clip: String, bundle: Bundle = .main) -> [Facing: [SpriteFrame]] {
        var result: [Facing: [SpriteFrame]] = [:]
        for facing in Facing.allCases {
            var frames: [SpriteFrame] = []
            var index = 0
            while let frame = frame(String(format: "%@_%@_%@_%02d", prefix, clip, facing.rawValue, index), bundle: bundle) {
                frames.append(frame)
                index += 1
            }
            if !frames.isEmpty { result[facing] = frames }
        }
        return result
    }
}

/// Picks frames for one actor from per-clip, per-facing frame lists and advances looping clips by time.
struct ClipAnimator {
    /// clip name -> facing -> frames
    let clips: [String: [Facing: [SpriteFrame]]]
    private(set) var facing: Facing = .south
    private(set) var clip = ""
    private var elapsed = 0.0
    private var frameIndex = 0

    init(clips: [String: [Facing: [SpriteFrame]]]) {
        self.clips = clips.filter { !$0.value.isEmpty }
    }

    var isEmpty: Bool { clips.isEmpty }

    /// Advances `clip`, facing `facing` if that clip has frames for it. `fps` 0 holds the current frame (frozen).
    mutating func advance(clip newClip: String, facing newFacing: Facing?, dt: Double, fps: Double) -> SpriteFrame? {
        let clip = clips[newClip] != nil ? newClip : (clips.keys.sorted().first ?? "")
        if clip != self.clip { self.clip = clip; elapsed = 0; frameIndex = 0 }
        if let newFacing, clips[clip]?[newFacing] != nil { facing = newFacing }
        guard let frames = clips[clip]?[facing] ?? clips[clip]?.values.first, !frames.isEmpty else { return nil }
        // fps 0 freezes on the current frame (the Visitor while watched).
        if fps > 0 { elapsed += dt; frameIndex = Int(elapsed * fps) % frames.count }
        return frames[frameIndex % frames.count]
    }
}
