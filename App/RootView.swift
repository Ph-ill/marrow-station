import MarrowSim
import SpriteKit
import SwiftUI

/// Loads Content once at launch and shows the game, or the validation errors if the bundle's data is bad.
struct RootView: View {
    @State private var boot = Boot.load()

    var body: some View {
        switch boot {
        case .ready(let scene, let palette):
            PlayRoot(scene: scene, palette: palette)
        case .failed(let message):
            ContentErrorView(message: message)
        }
    }
}

/// M0.5 by default; the M0.4 scenes remain available through launch flags and HUD controls.
struct PlayRoot: View {
    let scene: GameScene
    let palette: Palette
    @State private var showSpike = SpikeLaunch.requested
    @State private var startedRoundTrip = false
    @State private var showWalk = ProcessInfo.processInfo.arguments.contains("walkRoundTrip") || ProcessInfo.processInfo.arguments.contains("walkScene")
    @State private var darkScene: DarkSliceScene

    init(scene: GameScene, palette: Palette) {
        self.scene = scene
        self.palette = palette
        _darkScene = State(initialValue: DarkSliceScene(content: scene.content, palette: palette))
    }

    var body: some View {
        Group {
            if showSpike {
                VisionSpikeScreen(content: scene.content, palette: palette, onExit: { showSpike = false })
                    .ignoresSafeArea()
            } else if showWalk {
                GameView(scene: scene, palette: palette)
            } else {
                StableSpriteHost(scene: darkScene).ignoresSafeArea()
            }
        }
        .onAppear {
            darkScene.onSpikeRequested = { showSpike = true }
            darkScene.onWalkRequested = { showWalk = true }
            scene.readout.onSpikeRequested = { showSpike = true }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("walkRoundTrip"), !startedRoundTrip {
                startedRoundTrip = true
                scene.readout.timeScale = 60
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { showSpike = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { showSpike = false }
            }
            #endif
        }
    }
}

enum Boot {
    case ready(GameScene, Palette)
    case failed(String)

    static func load(bundle: Bundle = .main) -> Boot {
        do {
            guard let resources = bundle.resourceURL else {
                return .failed("The app bundle has no resource directory.")
            }
            let content = try Content.load(from: resources.appendingPathComponent("Content"))
            let palette = try Palette.load(bundle: bundle, requiring: TileLayer.paletteNames + GameView.paletteNames + VisionSpikeScene.paletteNames)
            let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
            let scene = GameScene(content: content, palette: palette, seed: UInt64(content.map.seed), buildNumber: build)
            logLine("content OK (\(Content.fileNames.count) files), build \(build), seed \(content.map.seed)")
            return .ready(scene, palette)
        } catch {
            logLine("boot failed: \(error)")
            return .failed(String(describing: error))
        }
    }
}

/// One line on stderr (unbuffered), visible in Console.app and captured by the CI simulator smoke test.
func logLine(_ message: String) {
    FileHandle.standardError.write(Data("MarrowStation: \(message)\n".utf8))
}

struct GameView: View {
    static let paletteNames = ["void", "steel", "steel_hi", "bone", "sodium_core", "teletype", "ink", "marrow", "cartilage"]

    let scene: GameScene
    let palette: Palette

    var body: some View {
        ZStack {
            // An SKView we own, instead of SpriteView. SpriteView's showsFPS overlay was the "1.0 fps"
            // readout, and rebuilding that view on each HUD tick was a way to stall the display link.
            StableSpriteHost(scene: scene)
                .ignoresSafeArea()
            WalkHUDOverlay(ui: scene.ui, readout: scene.readout, palette: palette)
        }
        .background(Color(uiColor: palette.color("void")))
    }
}

/// One SKView for the life of the scene. `updateUIView` does not present the scene again.
private struct StableSpriteHost: UIViewRepresentable {
    let scene: SKScene

    func makeUIView(context: Context) -> SKView {
        let view = SKView()
        view.preferredFramesPerSecond = 60
        view.ignoresSiblingOrder = true
        // Development readout, bottom-right. Remove before release.
        view.showsFPS = true
        view.presentScene(scene)
        return view
    }

    static func dismantleUIView(_ view: SKView, coordinator: ()) {
        view.presentScene(nil)
    }

    func updateUIView(_ view: SKView, context: Context) {
        if view.preferredFramesPerSecond != 60 {
            view.preferredFramesPerSecond = 60
        }
        if view.scene !== scene {
            view.presentScene(scene)
        }
    }
}

struct ContentErrorView: View {
    let message: String

    var body: some View {
        ScrollView {
            Text(message)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .textSelection(.enabled)
        }
        .background(Color.black)
    }
}
