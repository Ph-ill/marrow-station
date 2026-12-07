import MarrowSim
import SpriteKit
import SwiftUI

/// Loads Content once at launch and shows the game, or the validation errors if the bundle's data is bad.
struct RootView: View {
    @State private var boot = Boot.load()

    var body: some View {
        switch boot {
        case .ready(let scene, let palette):
            GameView(scene: scene, palette: palette)
        case .failed(let message):
            ContentErrorView(message: message)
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
            let palette = try Palette.load(bundle: bundle, requiring: TileLayer.paletteNames + GameView.paletteNames)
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
    static let paletteNames = ["void", "steel", "steel_hi", "bone", "sodium_core", "teletype", "ink"]

    let scene: GameScene
    let palette: Palette

    var body: some View {
        ZStack(alignment: .top) {
            SpriteView(scene: scene,
                       preferredFramesPerSecond: 60,
                       options: [.ignoresSiblingOrder],
                       debugOptions: [.showsFPS, .showsNodeCount, .showsDrawCount])
                .ignoresSafeArea()
            DebugOverlay(readout: scene.readout,
                         ink: Color(uiColor: palette.color("teletype")),
                         panel: Color(uiColor: palette.color("ink", alpha: 0.7)))
                .padding(.top, 4)
        }
        .background(Color(uiColor: palette.color("void")))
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
