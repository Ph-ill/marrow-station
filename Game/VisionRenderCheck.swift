#if DEBUG
import MarrowSim
import Metal
import SpriteKit

/// Read the real composite pixels, including a tall overhang crossing a tile LOS boundary.
enum VisionRenderCheck {
    static func run(device: MTLDevice, queue: MTLCommandQueue, tuning: UIFile.Vision) {
        let scene = SKScene(size: CGSize(width: 160, height: 120))
        scene.anchorPoint = .zero
        scene.backgroundColor = .black
        let material = VisionMaterial(tuning: tuning, tilePt: 20, arenaTilesY: 6)
        scene.addChild(material.world)
        var bytes = [UInt8](repeating: 0, count: 8 * 6 * 4)
        for y in 0..<6 {
            for x in 0..<8 {
                let i = (y * 8 + x) * 4
                bytes[i + 2] = (y >= 3 && x >= 4) ? 0 : 255
                bytes[i + 3] = 255
                // West lamp, outside the north cone, and a remembered south tile.
                if x == 1 && y == 2 { bytes[i] = 204 }
                if x == 1 && y == 0 { bytes[i + 1] = 255 }
            }
        }
        material.attach(texture: SKTexture(data: Data(bytes), size: CGSize(width: 8, height: 6)))
        let white = SKTexture(data: Data([255, 255, 255, 255]), size: CGSize(width: 1, height: 1))
        let red = SKTexture(data: Data([255, 0, 0, 255]), size: CGSize(width: 1, height: 1))
        let floor = SKSpriteNode(texture: white, size: scene.size)
        floor.anchorPoint = .zero
        material.world.addChild(floor)
        let tall = SKSpriteNode(texture: red, size: CGSize(width: 12, height: 65))
        tall.anchorPoint = CGPoint(x: 0.5, y: 0)
        tall.position = CGPoint(x: 90, y: 40)
        tall.zPosition = 1
        material.world.addChild(tall)
        precondition(material.world.children.allSatisfy { ($0 as? SKSpriteNode)?.shader == nil },
                     "world nodes must use default shading in every mode")

        let renderer = SKRenderer(device: device)
        renderer.scene = scene
        // Independent scales, Retina, nonzero viewport origin.
        let viewport = CGRect(x: 6, y: 4, width: 480, height: 240)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
                                                                 width: 492, height: 248, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let target = device.makeTexture(descriptor: descriptor) else { fatalError("pixel target unavailable") }
        var frame = 0
        func render() -> [UInt8] {
            for _ in 0..<3 {
                renderer.update(atTime: Double(frame) / 60)
                frame += 1
                let transform = VisionViewportTransform(sceneMin: .zero, sceneSize: SIMD2(160, 120),
                                                        viewportOrigin: SIMD2(6, 4), viewportSize: SIMD2(480, 240))
                material.setFrame(sceneOrigin: transform.origin, scenePerPixel: transform.perPixel,
                                  player: SIMD2(90, 10), aim: .pi / 2,
                                  originMap: .zero, texSize: SIMD2(8, 6))
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = target
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].storeAction = .store
                pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
                guard let buffer = queue.makeCommandBuffer() else { fatalError("pixel buffer unavailable") }
                renderer.render(withViewport: viewport, commandBuffer: buffer, renderPassDescriptor: pass)
                buffer.commit()
                buffer.waitUntilCompleted()
                precondition(buffer.status == .completed, "pixel render failed")
            }
            var pixels = [UInt8](repeating: 0, count: target.width * target.height * 4)
            pixels.withUnsafeMutableBytes { raw in
                target.getBytes(raw.baseAddress!, bytesPerRow: target.width * 4,
                                from: MTLRegionMake2D(0, 0, target.width, target.height), mipmapLevel: 0)
            }
            return pixels
        }
        func pixel(_ pixels: [UInt8], _ x: Int, _ y: Int) -> [UInt8] {
            let px = 6 + x * 3, py = 4 + (120 - y) * 2
            let i = (py * target.width + px) * 4
            return Array(pixels[i..<(i + 3)])
        }
        let shaded = render()
        let north = pixel(shaded, 70, 90), south = pixel(shaded, 70, 10)
        let overhang = pixel(shaded, 90, 90), blocked = pixel(shaded, 110, 90)
        let pool = pixel(shaded, 30, 50), memory = pixel(shaded, 30, 10)
        logLine("vision pixel values north \(north) south \(south) overhang \(overhang) blocked \(blocked) pool \(pool) memory \(memory)")
        precondition(north.allSatisfy { $0 > 160 }, "north cone mirrored or scaled incorrectly")
        precondition(south.allSatisfy { $0 < 40 }, "south unexpectedly revealed")
        precondition(overhang.allSatisfy { $0 < 40 }, "overhang must use its screen tile LOS")
        precondition(pixel(shaded, 90, 50)[0] > 160, "visible tall foot must stay lit")
        precondition(blocked.allSatisfy { $0 < 40 }, "light leaked through occlusion boundary")
        precondition(pool.allSatisfy { $0 > 180 }, "west lamp pool must remain lit outside cone")
        precondition(memory.allSatisfy { (80...100).contains($0) }, "memory fade missing")
        material.setFallback(true)
        let fallback = render()
        precondition(pixel(fallback, 110, 90).allSatisfy { $0 > 160 }, "fallback cone must ignore LOS")
        material.setEnabled(false)
        let off = render()
        precondition(pixel(off, 110, 90).allSatisfy { $0 > 245 }, "OFF must bypass vision")
        precondition(pixel(off, 90, 90)[0] > 245 && pixel(off, 90, 90)[1] < 10, "OFF tall sprite changed")
        material.setEnabled(true)
        material.setFallback(false)
        precondition(pixel(render(), 110, 90).allSatisfy { $0 < 40 }, "vision must resume after OFF")
        logLine("vision pixels PASS: single composite, north cone, Retina viewport, pixel overhang, occlusion, lit pool, memory, fallback and OFF")
    }
}
#endif
