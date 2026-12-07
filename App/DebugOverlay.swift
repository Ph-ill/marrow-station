import SwiftUI

/// Top-centre debug strip: cycle, phase and time in phase, plus a fast-forward toggle.
/// Sits between where the Quota and Power cards will go (`ui.json` `walkModeHud`).
struct DebugOverlay: View {
    let readout: DebugReadout
    let ink: Color
    let panel: Color

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(readout.phaseLine)
                    .font(.system(.callout, design: .monospaced).weight(.bold))
                Text(readout.detailLine)
                    .font(.system(.caption2, design: .monospaced))
                    .opacity(0.8)
            }
            .allowsHitTesting(false)

            Button {
                readout.cycleTimeScale()
            } label: {
                Text("\(readout.timeScale)×")
                    .font(.system(.callout, design: .monospaced).weight(.bold))
                    .frame(minWidth: 44, minHeight: 32)
            }
            .buttonStyle(.bordered)
            .tint(ink)
            .accessibilityLabel("Debug time scale \(readout.timeScale) times")
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(panel, in: RoundedRectangle(cornerRadius: 6))
    }
}
