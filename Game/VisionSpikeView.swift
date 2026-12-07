import MarrowSim
import MetalKit
import SpriteKit
import SwiftUI
import UIKit

/// How the spike is opened. The walk HUD sets the callback. CI sets the env var and passes `visionSpike`
/// (no leading dash, so `simctl` does not treat it as its own flag).
enum SpikeLaunch {
    static var requested: Bool {
        let env = ProcessInfo.processInfo.environment["MARROW_VISION_SPIKE"]
        if env == "1" { return true }
        return ProcessInfo.processInfo.arguments.contains {
            $0 == "visionSpike" || $0 == "-visionSpike" || $0 == "--vision-spike"
        }
    }
}

/// Metal view that draws the spike with `SKRenderer`, so one command buffer covers the whole frame and
/// `gpuEndTime - gpuStartTime` is an upper bound on the shader (§12.5: ≤ 1.5 ms on an iPhone 12).
struct VisionSpikeScreen: UIViewRepresentable {
    let content: Content
    let palette: Palette
    let onExit: () -> Void

    func makeUIView(context: Context) -> VisionSpikeHost {
        let host = VisionSpikeHost(content: content, palette: palette)
        host.onExit = onExit
        return host
    }

    func updateUIView(_ host: VisionSpikeHost, context: Context) {
        host.onExit = onExit
    }
}

final class VisionSpikeHost: UIView, MTKViewDelegate {
    var onExit: (() -> Void)?

    private let scene: VisionSpikeScene
    private let palette: Palette
    private let metal = MTKView()
    private var renderer: SKRenderer?
    private var commandQueue: MTLCommandQueue?
    private let readout = UILabel()
    private let modeButton = UIButton(type: .system)
    private let autoButton = UIButton(type: .system)
    private let exitButton = UIButton(type: .system)

    private var drawn = 0
    private var windowStart = CACurrentMediaTime()
    private var windowFrames = 0
    private var cpuSeconds = 0.0
    private var fps = 0.0
    private var cpuMs = 0.0
    private var gpuSamples: [Double] = []
    private var gpuMissing = 0
    private var labelTick = CACurrentMediaTime()

    init(content: Content, palette: Palette) {
        scene = VisionSpikeScene(content: content, palette: palette)
        self.palette = palette
        super.init(frame: .zero)
        backgroundColor = palette.color("void")
        isMultipleTouchEnabled = false
        metal.translatesAutoresizingMaskIntoConstraints = true
        metal.framebufferOnly = true
        metal.isPaused = false
        metal.enableSetNeedsDisplay = false
        metal.preferredFramesPerSecond = 60
        metal.isUserInteractionEnabled = false
        metal.colorPixelFormat = .bgra8Unorm
        metal.clearColor = Self.clear(palette.color("void"))
        addSubview(metal)
        configure(modeButton, action: #selector(toggleMode))
        configure(autoButton, action: #selector(toggleAuto))
        configure(exitButton, action: #selector(exitSpike))
        exitButton.setTitle("WALK", for: .normal)
        readout.font = .monospacedSystemFont(ofSize: 12, weight: .bold)
        readout.textColor = palette.color("bone")
        readout.backgroundColor = palette.color("void").withAlphaComponent(0.88)
        readout.numberOfLines = 0
        readout.isUserInteractionEnabled = false
        addSubview(readout)
        refreshButtons()
        refreshLabel(force: true)

        guard let device = MTLCreateSystemDefaultDevice() else {
            logLine("vision spike metal unavailable")
            readout.text = "Metal is unavailable on this device."
            return
        }
        metal.device = device
        commandQueue = device.makeCommandQueue()
        let renderer = SKRenderer(device: device)
        renderer.scene = scene
        renderer.ignoresSiblingOrder = true
        self.renderer = renderer
        metal.delegate = self
        logLine("vision spike metal preferredFramesPerSecond \(metal.preferredFramesPerSecond)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        metal.isPaused = false
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        metal.isPaused = false
        metal.frame = bounds
        let safe = safeAreaInsets
        var x = safe.left + 12
        let y = safe.top + 8
        for button in [modeButton, autoButton, exitButton] {
            let width = max(button.intrinsicContentSize.width + 8, 96)
            button.frame = CGRect(x: x, y: y, width: width, height: 56)
            x += width + 8
        }
        let height: CGFloat = 72
        readout.frame = CGRect(x: safe.left + 12,
                               y: bounds.height - safe.bottom - height - 8,
                               width: bounds.width - safe.left - safe.right - 24,
                               height: height)
        scene.adopt(viewSize: bounds.size, contentScale: metal.contentScaleFactor)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let point = touches.first?.location(in: self) else { return }
        scene.aim(at: point, viewSize: bounds.size)
        refreshButtons()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let point = touches.first?.location(in: self) else { return }
        scene.aim(at: point, viewSize: bounds.size)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        let scale = view.bounds.width > 1 ? size.width / view.bounds.width : view.contentScaleFactor
        scene.adopt(viewSize: view.bounds.size, contentScale: scale)
    }

    func draw(in view: MTKView) {
        view.isPaused = false
        guard let renderer, let commandQueue, let commandBuffer = commandQueue.makeCommandBuffer(),
              let descriptor = view.currentRenderPassDescriptor else { return }
        let bounds = view.bounds.size
        let sceneSize = (bounds.width >= 64 && bounds.height >= 64) ? bounds : (view.window?.bounds.size ?? bounds)
        let scale = sceneSize.width > 1 && view.drawableSize.width > 1
            ? view.drawableSize.width / sceneSize.width : view.contentScaleFactor
        if drawn == 0 {
            logLine("vision spike view \(Int(bounds.width))x\(Int(bounds.height)) drawable \(Int(view.drawableSize.width))x\(Int(view.drawableSize.height))")
        }
        scene.adopt(viewSize: sceneSize, contentScale: scale)

        let now = CACurrentMediaTime()
        renderer.update(atTime: now)
        let encoded = CACurrentMediaTime()
        renderer.render(withViewport: CGRect(origin: .zero, size: view.drawableSize),
                        commandBuffer: commandBuffer, renderPassDescriptor: descriptor)
        cpuSeconds += CACurrentMediaTime() - encoded

        commandBuffer.addCompletedHandler { [weak self] buffer in
            let ms = (buffer.gpuEndTime - buffer.gpuStartTime) * 1000
            DispatchQueue.main.async {
                self?.noteGPU(ms)
            }
        }
        if let drawable = view.currentDrawable {
            commandBuffer.present(drawable)
        }
        commandBuffer.commit()

        drawn += 1
        windowFrames += 1
        if now - windowStart >= 1 {
            fps = Double(windowFrames) / (now - windowStart)
            cpuMs = windowFrames > 0 ? cpuSeconds / Double(windowFrames) * 1000 : 0
            windowFrames = 0
            cpuSeconds = 0
            windowStart = now
        }
        if now - labelTick >= 0.25 {
            labelTick = now
            refreshLabel(force: false)
        }
    }

    private func noteGPU(_ ms: Double) {
        if ms > 0, ms < 100 {
            gpuSamples.append(ms)
            if gpuSamples.count > 60 { gpuSamples.removeFirst(gpuSamples.count - 60) }
        } else {
            gpuMissing += 1
        }
    }

    private var gpuAverage: Double? {
        guard gpuSamples.count >= 20 else { return nil }
        return gpuSamples.reduce(0, +) / Double(gpuSamples.count)
    }

    private func refreshLabel(force: Bool) {
        let mode = scene.fallback ? "FALLBACK" : "SHADER"
        let spin = scene.autoRotate ? "AUTO" : "AIM"
        let gpuText: String
        let verdict: String
        if let gpu = gpuAverage {
            gpuText = String(format: "gpu %.2f ms", gpu)
            if drawn < 90 {
                verdict = "warming"
            } else if fps >= 59, gpu <= 1.5 {
                verdict = "PASS  fps ≥ 59 and gpu ≤ 1.5 ms"
            } else if fps < 59, gpu > 1.5 {
                verdict = "FAIL  fps and gpu"
            } else if fps < 59 {
                verdict = "FAIL fps  (need ≥ 59)"
            } else {
                verdict = "FAIL gpu  (need ≤ 1.5 ms)"
            }
        } else if drawn >= 90, gpuMissing > 20 {
            gpuText = "gpu n/a"
            verdict = fps >= 59 ? "gpu n/a — not a pass" : "FAIL fps · gpu n/a"
        } else {
            gpuText = "gpu …"
            verdict = "warming"
        }
        let numbers = String(format: "%.1f fps · cpu %.1f ms · %@ · los %.1f ms",
                             fps, cpuMs, gpuText, scene.losMilliseconds)
        readout.text = "\(mode) · \(spin) · \(scene.spriteCount) sprites · \(scene.tallCount) tall\n\(numbers)\n\(verdict)"
        if force { readout.setNeedsLayout() }
    }

    @objc private func toggleMode() {
        scene.toggleFallback()
        refreshButtons()
        refreshLabel(force: true)
    }

    @objc private func toggleAuto() {
        scene.toggleAutoRotate()
        refreshButtons()
        refreshLabel(force: true)
    }

    @objc private func exitSpike() {
        onExit?()
    }

    private func refreshButtons() {
        modeButton.setTitle(scene.fallback ? "FALLBACK" : "SHADER", for: .normal)
        autoButton.setTitle(scene.autoRotate ? "AUTO" : "AIM", for: .normal)
        setNeedsLayout()
    }

    private func configure(_ button: UIButton, action: Selector) {
        button.titleLabel?.font = .monospacedSystemFont(ofSize: 13, weight: .bold)
        button.setTitleColor(palette.color("ink"), for: .normal)
        button.backgroundColor = palette.color("bone")
        button.layer.borderColor = palette.color("marrow").cgColor
        button.layer.borderWidth = 2
        button.layer.cornerRadius = 4
        button.addTarget(self, action: action, for: .touchUpInside)
        addSubview(button)
    }

    private static func clear(_ color: SKColor) -> MTLClearColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return MTLClearColor(red: Double(r), green: Double(g), blue: Double(b), alpha: 1)
    }
}
