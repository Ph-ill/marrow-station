import SpriteKit

/// Cached at layout changes, not every frame. Binary pixel-art coverage in the exact draw order
/// carries the topmost sprite's foot tile to the single composite. Floor pixels have B = 0.
/// One nearest texture read per composite pixel; no extra GPU render pass or sprite shaders.
enum VisionFootMask {
    static func build(sprites: [SKSpriteNode], tilePt: CGFloat, arenaRows: Int) -> (SKTexture, CGRect) {
        let bounds = sprites.reduce(CGRect.null) { $0.union($1.frame) }.integral
        let width = max(1, Int(bounds.width)), height = max(1, Int(bounds.height))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        var coverage: [ObjectIdentifier: (Int, Int, [UInt8])] = [:]
        for node in sprites.sorted(by: { $0.zPosition < $1.zPosition }) {
            guard let texture = node.texture else { continue }
            let key = ObjectIdentifier(texture)
            if coverage[key] == nil {
                let image = texture.cgImage()
                let w = image.width, h = image.height
                var rgba = [UInt8](repeating: 0, count: w * h * 4)
                rgba.withUnsafeMutableBytes { raw in
                    let context = CGContext(data: raw.baseAddress, width: w, height: h,
                                            bitsPerComponent: 8, bytesPerRow: w * 4,
                                            space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                }
                coverage[key] = (w, h, rgba)
            }
            let (w, h, rgba) = coverage[key]!
            let frame = node.frame
            let footX = Int(floor(node.position.x / tilePt))
            // A foot on a tile's south edge belongs to the tile immediately north of that edge.
            let footY = arenaRows - 1 - Int(floor(node.position.y / tilePt))
            precondition((-128...127).contains(footX) && (-128...127).contains(footY))
            for y in max(0, Int(frame.minY - bounds.minY))..<min(height, Int(ceil(frame.maxY - bounds.minY))) {
                for x in max(0, Int(frame.minX - bounds.minX))..<min(width, Int(ceil(frame.maxX - bounds.minX))) {
                    let u = (bounds.minX + CGFloat(x) + 0.5 - frame.minX) / frame.width
                    let v = (bounds.minY + CGFloat(y) + 0.5 - frame.minY) / frame.height
                    guard u >= 0, u < 1, v >= 0, v < 1 else { continue }
                    let sx = min(w - 1, Int(u * CGFloat(w)))
                    let sy = min(h - 1, Int((1 - v) * CGFloat(h)))
                    guard rgba[(sy * w + sx) * 4 + 3] >= 128 else { continue }
                    let i = (y * width + x) * 4
                    bytes[i] = UInt8(footX + 128)
                    bytes[i + 1] = UInt8(footY + 128)
                    bytes[i + 2] = 255
                    bytes[i + 3] = 255
                }
            }
        }
        let texture = SKTexture(data: Data(bytes), size: CGSize(width: width, height: height))
        texture.filteringMode = .nearest
        return (texture, bounds)
    }
}
