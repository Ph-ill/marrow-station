import MarrowSim
import MetalKit
import SpriteKit
import SwiftUI
import UIKit
import Darwin

/// How the spike is opened. The walk HUD sets the callback. CI sets the env var and passes `visionSpike`
/// (no leading dash, so `simctl` does not treat it as its own flag).
enum SpikeLaunch {
    static let runToken: String = {
        let prefix = "autoBenchRun="
        return ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(prefix) }).map {
            String($0.dropFirst(prefix.count))
        } ?? ProcessInfo.processInfo.environment["MARROW_AUTOBENCH_RUN"] ?? UUID().uuidString
    }()
    static var autoBench: Bool {
        ProcessInfo.processInfo.environment["MARROW_AUTOBENCH"] == "1"
            || ProcessInfo.processInfo.arguments.contains("autoBench")
    }
    static var requested: Bool {
        if autoBench { return true }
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

    private var bench: VisionAutoBench?
    private var previousIdleTimer = false
    private var drawn = 0
    private var windowStart = CACurrentMediaTime()
    private var windowFrames = 0
    private var cpuSeconds = 0.0
    private var fps = 0.0
    private var cpuMs = 0.0
    private var measurements = VisionMeasurements()
    private var modeFrames = 0
    private var presentedTimes: [Double] = []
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
        #if DEBUG
        if SpikeLaunch.requested, let queue = commandQueue {
            VisionRenderCheck.run(device: device, queue: queue, tuning: content.ui.vision)
        }
        #endif
        if SpikeLaunch.autoBench {
            previousIdleTimer = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
            bench = VisionAutoBench()
            for button in [modeButton, autoButton, exitButton] { button.isEnabled = false }
            setBenchmarkMode(.off)
        }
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
        let height: CGFloat = 92
        readout.frame = CGRect(x: safe.left + 12,
                               y: bounds.height - safe.bottom - height - 8,
                               width: bounds.width - safe.left - safe.right - 24,
                               height: height)
        scene.adopt(viewSize: bounds.size, drawableSize: metal.drawableSize)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard bench == nil, let point = touches.first?.location(in: self) else { return }
        scene.aim(at: point, viewSize: bounds.size)
        refreshButtons()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard bench == nil, let point = touches.first?.location(in: self) else { return }
        scene.aim(at: point, viewSize: bounds.size)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        scene.adopt(viewSize: view.bounds.size, drawableSize: size)
    }

    func draw(in view: MTKView) {
        view.isPaused = false
        guard let renderer, let commandQueue, let commandBuffer = commandQueue.makeCommandBuffer(),
              let descriptor = view.currentRenderPassDescriptor else { return }
        let bounds = view.bounds.size
        let sceneSize = (bounds.width >= 64 && bounds.height >= 64) ? bounds : (view.window?.bounds.size ?? bounds)
        if drawn == 0 {
            logLine("vision spike view \(Int(bounds.width))x\(Int(bounds.height)) drawable \(Int(view.drawableSize.width))x\(Int(view.drawableSize.height))")
        }
        scene.adopt(viewSize: sceneSize, drawableSize: view.drawableSize)

        let config = "\(sceneSize.width)x\(sceneSize.height):\(view.drawableSize.width)x\(view.drawableSize.height):\(scene.spriteCount):\(VisionSpikeScene.layerCount):\(scene.autoRotate)"
        if measurements.configure(config) {
            // Restart from OFF, including if a resize occurred between completed modes.
            if bench != nil { bench = VisionAutoBench(); setBenchmarkMode(.off) }
            else { resetMeasurements(mode: scene.mode) }
        }
        let now = CACurrentMediaTime()
        renderer.update(atTime: now)
        let encoded = CACurrentMediaTime()
        renderer.render(withViewport: CGRect(origin: .zero, size: view.drawableSize),
                        commandBuffer: commandBuffer, renderPassDescriptor: descriptor)
        let frameCPU = (CACurrentMediaTime() - encoded) * 1000
        cpuSeconds += frameCPU / 1000

        let epoch = measurements.epoch
        let warmedUp = modeFrames >= 90
        let frameID = drawn
        let admitted = bench?.admit(frameID) == true
        if admitted { bench?.recordCPU(frameCPU, field: scene.losMilliseconds, fill: scene.uploadMilliseconds) }
        commandBuffer.addCompletedHandler { [weak self] buffer in
            let ms = (buffer.gpuEndTime - buffer.gpuStartTime) * 1000
            DispatchQueue.main.async {
                if let self, self.measurements.epoch == epoch, admitted {
                    self.bench?.recordGPU(id: frameID, ms, succeeded: buffer.status == .completed)
                }
                self?.measurements.record(id: frameID, epoch: epoch, time: CACurrentMediaTime(),
                                          milliseconds: ms, succeeded: buffer.status == .completed, warmedUp: warmedUp)
            }
        }
        if let drawable = view.currentDrawable {
            // The simulator SDK omits presentation handlers. Leave displayed fps unavailable there;
            // command submissions cannot substitute for the phone's display-cadence gate.
            #if !targetEnvironment(simulator)
            drawable.addPresentedHandler { [weak self] presented in
                let time = presented.presentedTime
                DispatchQueue.main.async {
                    guard let self, self.measurements.epoch == epoch, time > 0 else { return }
                    self.presentedTimes.append(time)
                }
            }
            #endif
            commandBuffer.present(drawable)
        }
        commandBuffer.commit()

        drawn += 1
        modeFrames += 1
        windowFrames += 1
        if now - windowStart >= 1 {
            presentedTimes = presentedTimes.filter { now - $0 <= 2 }.sorted()
            if let first = presentedTimes.first, let last = presentedTimes.last,
               last - first >= 0.75, now - last <= 0.25 {
                fps = Double(presentedTimes.count - 1) / (last - first)
            } else { fps = 0 }
            cpuMs = windowFrames > 0 ? cpuSeconds / Double(windowFrames) * 1000 : 0
            windowFrames = 0
            cpuSeconds = 0
            windowStart = now
        }
        if now - labelTick >= 0.25 {
            labelTick = now
            refreshLabel(force: false)
            advanceBenchmark(at: now)
        }
    }

    private func setBenchmarkMode(_ mode: VisionSpikeMode) {
        scene.benchmarkMode(mode)
        resetMeasurements(mode: mode)
    }

    private func resetMeasurements(mode: VisionSpikeMode) {
        measurements.reset(mode: mode, at: CACurrentMediaTime())
        modeFrames = 0
        presentedTimes.removeAll()
        fps = 0
        windowFrames = 0
        cpuSeconds = 0
        windowStart = CACurrentMediaTime()
        refreshButtons()
        refreshLabel(force: true)
    }

    private func advanceBenchmark(at now: Double) {
        guard let bench else { return }
        let gpu = measurements.average(at: now)
        switch bench.advance(at: now, warmedUp: modeFrames >= 90, fps: fps, gpu: gpu) {
        case .none: break
        case .measure: scene.resetBenchmarkMotion()
        case .mode(let mode): setBenchmarkMode(mode)
        case .done:
            self.bench = nil
            setBenchmarkMode(.shader)
            UIApplication.shared.isIdleTimerDisabled = previousIdleTimer
            for button in [modeButton, autoButton, exitButton] { button.isEnabled = true }
            bench.save()
        }
    }

    deinit {
        if bench != nil { UIApplication.shared.isIdleTimerDisabled = previousIdleTimer }
    }

    private func refreshLabel(force: Bool) {
        let mode = scene.mode.rawValue
        let spin = scene.autoRotate ? "AUTO" : "AIM"
        let gpu = measurements.average(at: CACurrentMediaTime())
        var gpuText = gpu.map { String(format: scene.mode == .off ? "baseline GPU %.2f ms" : "frame GPU %.2f ms", $0) }
            ?? (scene.mode == .off ? "baseline GPU n/a" : "frame GPU n/a")
        if scene.mode != .off, let gpu, let baseline = measurements.baseline {
            gpuText += String(format: " · shader ≈ %.2f ms", gpu - baseline)
        }
        let verdict = VisionVerdict.evaluate(mode: scene.mode, warmedUp: modeFrames >= 90,
                                             fps: fps, gpu: gpu, baseline: measurements.baseline).text
        let numbers = String(format: "%.1f displayed fps · cpu %.1f ms · %@ · field %.1f / fill %.1f ms · failed %d",
                             fps, cpuMs, gpuText, scene.losMilliseconds, scene.uploadMilliseconds,
                             measurements.failedBuffers)
        readout.text = "\(mode) · \(spin) · \(scene.intersectingCount)/\(scene.spriteCount) in view · \(scene.tallCount) tall\n\(numbers)\n\(verdict)"
        if force { readout.setNeedsLayout() }
    }

    @objc private func toggleMode() {
        scene.toggleMode()
        measurements.reset(mode: scene.mode, at: CACurrentMediaTime())
        modeFrames = 0
        presentedTimes.removeAll()
        fps = 0
        windowFrames = 0
        cpuSeconds = 0
        windowStart = CACurrentMediaTime()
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
        modeButton.setTitle(scene.mode.rawValue, for: .normal)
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
