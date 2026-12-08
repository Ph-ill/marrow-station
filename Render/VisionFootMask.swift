import MarrowSim
import SpriteKit

/// Cached at layout changes, not every frame. Binary pixel-art coverage in the exact draw order
/// carries the topmost sprite's foot tile (or stable table index) to the composite. Floor B = 0.
/// One nearest texture read per composite pixel; no extra GPU render pass or sprite shaders.
enum VisionFootMask {
    /// Keep opaque source spans alongside the art. Never read textures back from the GPU during
    /// scene construction: cgImage() can stall before SKRenderer/device setup on the simulator.
    struct Image {
        let texture: SKTexture
        let width: Int
        let height: Int
        let spans: [(y: Int, start: Int, end: Int)]

        init(texture: SKTexture, width: Int, height: Int, rgba: [UInt8]) {
            self.texture = texture
            self.width = width
            self.height = height
            var spans: [(Int, Int, Int)] = []
            for y in 0..<height {
                var x = 0
                while x < width {
                    if rgba[(y * width + x) * 4 + 3] < 128 { x += 1; continue }
                    let start = x
                    while x < width && rgba[(y * width + x) * 4 + 3] >= 128 { x += 1 }
                    spans.append((y, start, x))
                }
            }
            self.spans = spans
        }
    }

    static func build(sprites: [(node: SKSpriteNode, image: Image)], tilePt: CGFloat, arenaRows: Int,
                      footTiles: [ObjectIdentifier: TilePoint] = [:], indexed: Bool = false) -> (SKTexture, CGRect) {
        guard !sprites.isEmpty else {
            return (SKTexture(data: Data([0, 0, 0, 255]), size: CGSize(width: 1, height: 1)),
                    CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        let bounds = sprites.reduce(CGRect.null) { $0.union($1.node.frame) }.integral
        let width = max(1, Int(bounds.width)), height = max(1, Int(bounds.height))
        var pixels = [UInt32](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBufferPointer { buffer in
            for (index, entry) in sprites.enumerated().sorted(by: { $0.element.node.zPosition < $1.element.node.zPosition }) {
                let node = entry.node, image = entry.image
                let frame = node.frame
                // The spike's south-edge anchors belong to the tile immediately north of an
                // exact scene-row boundary. DarkSlice supplies simulation foot tiles explicitly
                // so interpolated actors retain its map-floor semantics without changing the spike.
                let foot = footTiles[ObjectIdentifier(node)] ?? TilePoint(
                    x: Int(floor(node.position.x / tilePt)),
                    y: arenaRows - 1 - Int(floor(node.position.y / tilePt)))
                let footX = foot.x, footY = foot.y
                precondition((-128...127).contains(footX) && (-128...127).contains(footY))
                precondition(!indexed || index < 65535)
                let code = indexed ? UInt32(index + 1) : (UInt32(footX + 128) | UInt32(footY + 128) << 8)
                let packed = (code | 0xFFFF0000).littleEndian
                let sx = frame.width / CGFloat(image.width), sy = frame.height / CGFloat(image.height)
                let ox = frame.minX - bounds.minX - 0.5, oy = frame.minY - bounds.minY - 0.5
                for span in image.spans {
                    let x0 = max(0, Int(ceil(ox + CGFloat(span.start) * sx)))
                    let x1 = min(width, Int(ceil(ox + CGFloat(span.end) * sx)))
                    let y0 = max(0, Int(ceil(oy + CGFloat(image.height - span.y - 1) * sy)))
                    let y1 = min(height, Int(ceil(oy + CGFloat(image.height - span.y) * sy)))
                    guard x1 > x0, y1 > y0 else { continue }
                    for y in y0..<y1 {
                        buffer.baseAddress!.advanced(by: y * width + x0).update(repeating: packed, count: x1 - x0)
                    }
                }
            }
        }
        let data = pixels.withUnsafeBytes { Data($0) }
        let texture = SKTexture(data: data, size: CGSize(width: width, height: height))
        texture.filteringMode = .nearest
        return (texture, bounds)
    }
}
