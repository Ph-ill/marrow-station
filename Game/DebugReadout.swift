import Foundation
import Observation

/// What the debug overlay shows. Written by `GameScene` a few times a second, read by SwiftUI.
@Observable
final class DebugReadout {
    static let timeScales = [1, 10, 60]

    var phaseLine = ""
    var detailLine = ""
    /// Debug fast-forward so Dusk and Night can be checked on device without waiting 5.5 minutes.
    var timeScale = 1
    /// Set by the shell that presents the walk scene. The M0.4 button calls `requestSpike()`.
    var onSpikeRequested: (() -> Void)?

    func requestSpike() {
        onSpikeRequested?()
    }

    func cycleTimeScale() {
        let index = Self.timeScales.firstIndex(of: timeScale) ?? 0
        timeScale = Self.timeScales[(index + 1) % Self.timeScales.count]
    }

    func set(phase: String, detail: String) {
        if phase != phaseLine { phaseLine = phase }
        if detail != detailLine { detailLine = detail }
    }
}
