import MarrowSim
import SwiftUI
import UIKit

/// Where the debug fast-forward control sits: inside the ticker, `gutter` from its right edge, `minTouch` on a side.
enum WalkHUD {
    static func timeScaleButton(in ui: UIFile) -> PointRect {
        let strip = ui.walkModeHud.tickerStrip
        let side = ui.minTouch
        return PointRect(x: strip.x + strip.width - ui.gutter - side,
                         y: strip.y + (strip.height - side) / 2,
                         width: side,
                         height: side)
    }

    /// Debug entry for the M0.4 vision spike. It sits in the 750×369 frame between the power card
    /// (ends at y 122) and the map button, clear of the stick zone.
    static let spikeButton = PointRect(x: 548, y: 148, width: 56, height: 56)
}

/// Placeholder Suture walk HUD. Rects come from `ui.json`; cured-hide panels and bone knobs come later.
/// The overlay does not take touches, so the stick underneath still receives them. The time-scale
/// control is hit-tested by `GameScene` in the same safe-area frame.
struct WalkHUDOverlay: View {
    let ui: UIFile
    let readout: DebugReadout
    let palette: Palette

    var body: some View {
        GeometryReader { geo in
            let sx = geo.size.width / CGFloat(ui.frameWidth)
            let sy = geo.size.height / CGFloat(ui.frameHeight)
            let walk = ui.walkModeHud
            ZStack {
                plate(walk.quotaCard, "QUOTA", sx, sy)
                plate(walk.powerCard, "POWER", sx, sy)
                ticker(sx, sy)
                plate(walk.mapButton, "MAP", sx, sy)
                plate(WalkHUD.spikeButton, "M0.4", sx, sy)
                plate(walk.contextPrompt, "NEAR", sx, sy)
                plate(walk.buildButton, "BUILD", sx, sy)
                plate(walk.sprintButton, "SPRINT", sx, sy)
                plate(walk.toolButton, "TOOL", sx, sy)
                plate(walk.contextButton, "CONTEXT", sx, sy)
                scaleControl(sx, sy)
                stickNub(sx, sy)
            }
        }
        .allowsHitTesting(false)
    }

    private var label: Font {
        .system(size: CGFloat(ui.minLabelPt), weight: .bold, design: .monospaced)
    }

    private func placed<Content: View>(_ rect: PointRect, sx: CGFloat, sy: CGFloat,
                                       @ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(width: CGFloat(rect.width) * sx, height: CGFloat(rect.height) * sy)
            .position(x: CGFloat(rect.x + rect.width / 2) * sx, y: CGFloat(rect.y + rect.height / 2) * sy)
    }

    private func plate(_ rect: PointRect, _ title: String, _ sx: CGFloat, _ sy: CGFloat) -> some View {
        placed(rect, sx: sx, sy: sy) {
            Text(title)
                .font(label)
                .foregroundStyle(ink)
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(bone, in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(marrow, lineWidth: 2))
        }
    }

    private func ticker(_ sx: CGFloat, _ sy: CGFloat) -> some View {
        let strip = ui.walkModeHud.tickerStrip
        let button = WalkHUD.timeScaleButton(in: ui)
        let trailing = strip.x + strip.width - button.x
        return placed(strip, sx: sx, sy: sy) {
            VStack(alignment: .leading, spacing: 2) {
                Text(readout.phaseLine)
                Text(readout.detailLine)
            }
            .font(label)
            .foregroundStyle(ink)
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.leading, CGFloat(ui.gutter) * sx)
            .padding(.trailing, CGFloat(trailing) * sx)
            .background(bone, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(marrow, lineWidth: 2))
        }
    }

    private func scaleControl(_ sx: CGFloat, _ sy: CGFloat) -> some View {
        placed(WalkHUD.timeScaleButton(in: ui), sx: sx, sy: sy) {
            Text("\(readout.timeScale)×")
                .font(label)
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(bone, in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(marrow, lineWidth: 2))
                .accessibilityLabel("Debug time scale \(readout.timeScale) times")
        }
    }

    private func stickNub(_ sx: CGFloat, _ sy: CGFloat) -> some View {
        let nub = ui.walkModeHud.stickNub
        let centre = nub.restCentre
        return Circle()
            .stroke(cartilage, lineWidth: 2)
            .background(Circle().fill(bone.opacity(0.35)))
            .frame(width: CGFloat(nub.ringRadius * 2) * sx, height: CGFloat(nub.ringRadius * 2) * sy)
            .position(x: CGFloat(centre[0]) * sx, y: CGFloat(centre[1]) * sy)
    }

    private var ink: Color { Color(uiColor: palette.color("ink")) }
    private var bone: Color { Color(uiColor: palette.color("bone")) }
    private var marrow: Color { Color(uiColor: palette.color("marrow")) }
    private var cartilage: Color { Color(uiColor: palette.color("cartilage")) }
}
