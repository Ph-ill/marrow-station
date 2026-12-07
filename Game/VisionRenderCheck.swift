#if DEBUG
import MarrowSim
import Metal
import SpriteKit

/// Read actual shader pixels, rather than accepting SKRenderer.update logs as rendering evidence.
/// The asymmetric north cone at 3x scale also checks a tall foot south of an occlusion boundary.
enum VisionRenderCheck {
    static func run(device: MTLDevice, queue: MTLCommandQueue, tuning: UIFile.Vision) {
        let scene = SKScene(size: CGSize(width: 160, height: 120))
        scene.anchorPoint = .zero
        scene.backgroundColor = .black
        let material = VisionMaterial(tuning: tuning, tilePt: 20, arenaTilesY: 6)
        var bytes = [UInt8](repeating: 0, count: 8 * 6 * 4)
        for y in 0..<6 {
            for x in 0..<8 {
                let i = (y * 8 + x) * 4
                bytes[i + 2] = (y >= 3 && x >= 4) ? 0 : 255
                bytes[i + 3] = 255
            }
        }
        material.attach(texture: SKTexture(data: Data(bytes), size: CGSize(width: 8, height: 6)))
        let white = SKTexture(data: Data([255, 255, 255, 255]), size: CGSize(width: 1, height: 1))
        let red = SKTexture(data: Data([255, 0, 0, 255]), size: CGSize(width: 1, height: 1))
        let floor = SKSpriteNode(texture: white, size: scene.size)
        floor.anchorPoint = .zero
        material.apply(to: floor, tall: false, hideUnseen: false, foot: .zero)
        scene.addChild(floor)
        let tall = SKSpriteNode(texture: red, size: CGSize(width: 12, height: 65))
        tall.anchorPoint = CGPoint(x: 0.5, y: 0)
        tall.position = CGPoint(x: 90, y: 40)
        tall.zPosition = 1
        material.apply(to: tall, tall: true, hideUnseen: true, foot: SIMD2(90, 50))
        scene.addChild(tall)

        let renderer = SKRenderer(device: device)
        renderer.scene = scene
        // Exercise independent X/Y scales as well as Retina (3x, 2x) and a nonzero viewport origin.
        let viewport = CGRect(x: 6, y: 4, width: 480, height: 240)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
                                                                 width: 492, height: 248, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let target = device.makeTexture(descriptor: descriptor) else { fatalError("pixel target unavailable") }
        for frame in 0..<3 {
            renderer.update(atTime: Double(frame) / 60)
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
        func pixel(_ x: Int, _ y: Int) -> [UInt8] {
            let px = 6 + x * 3, py = 4 + (120 - y) * 2
            let i = (py * target.width + px) * 4
            return Array(pixels[i..<(i + 3)])
        }
        let north = pixel(70, 90), south = pixel(70, 10)
        let overhang = pixel(90, 90), blocked = pixel(110, 90)
        logLine("vision pixel values north \(north) south \(south) overhang \(overhang) blocked \(blocked)")
        precondition(north.allSatisfy { $0 > 160 }, "north cone mirrored or scaled incorrectly")
        precondition(south.allSatisfy { $0 < 40 }, "south unexpectedly revealed")
        precondition(overhang[0] > 160 && overhang[1] < 20, "tall overhang must use its visible foot")
        precondition(blocked.allSatisfy { $0 < 40 }, "light leaked through occlusion boundary")
        logLine("vision pixels PASS: north cone, Retina viewport, tall foot and occlusion")
    }
}
#endif
