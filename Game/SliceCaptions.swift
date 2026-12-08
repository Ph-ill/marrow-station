import Foundation
import MarrowSim

/// One shared queue for gameplay messages and sound captions. Repair and Visitor captions remain
/// visible while those loops play; transient lines stay long enough to read and then make room.
struct SliceCaptions {
    private struct Line {
        let text: String
        var seconds: Double
    }
    private var visible: [Line] = []
    private var waiting: [Line] = []
    private var hasAmbience = false
    private var repair: String?
    private var visitor: String?

    mutating func reset() { self = SliceCaptions() }

    mutating func enqueue(_ text: String, seconds: Double = 2.2) {
        let line = Line(text: text, seconds: seconds)
        if visible.count < transientCapacity { visible.append(line) }
        else { waiting.append(line) }
    }

    mutating func consume(_ sounds: [DarkSliceSoundEvent], messages: [DarkSlice.Caption]) {
        for sound in sounds {
            switch sound {
            case .stationAmbience:
                if !hasAmbience { enqueue("[station hum]"); hasAmbience = true }
            case .duskSiren: enqueue("[siren wails]")
            case let .lampSnuffed(dx, dy): enqueue(soundText("lamp snuffs out", dx, dy))
            case let .relayBroken(dx, dy): enqueue(soundText("relay down", dx, dy))
            case let .relayFixed(dx, dy): enqueue(soundText("relay fixed: chime", dx, dy))
            case let .cascadeWave(dx, dy): enqueue(soundText("cascade whooshes", dx, dy))
            case let .repairStarted(dx, dy): repair = soundText("repair hum", dx, dy)
            case .repairStopped: repair = nil
            case let .lampRelit(dx, dy): enqueue(soundText("lamp relit: chime", dx, dy))
            case let .visitorApproaching(dx, dy):
                if visitor == nil {
                    visible.removeAll { $0.text == "[drone falls silent]" }
                    waiting.removeAll { $0.text == "[drone falls silent]" }
                }
                visitor = soundText(hypot(dx, dy) <= 3 ? "drone close" : "low drone", dx, dy)
            case .visitorSilent:
                if visitor != nil { visitor = nil; enqueue("[drone falls silent]") }
            case let .taken(dx, dy): enqueue(soundText("Reach sting", dx, dy))
            case .wakeGasp: enqueue("[wake gasp]")
            }
        }
        for message in messages {
            // These existing gameplay messages describe the sounds already captioned above.
            switch message.text {
            case "relay down", "relay fixed", "lamp snuffed", "lamp severed", "lamp repaired", "exhale (close)", "exhale fades": continue
            default:
                let arrow = direction(message.dx, message.dy)
                enqueue(arrow.isEmpty ? message.text : "\(message.text) \(arrow)")
            }
        }
        fitLines()
    }

    mutating func advance(_ dt: Double) -> String {
        let elapsed = max(0, min(dt, 0.1))
        for i in visible.indices { visible[i].seconds -= elapsed }
        visible.removeAll { $0.seconds <= 0 }
        fitLines()
        return (visible.map(\.text) + [repair, visitor].compactMap { $0 }).joined(separator: "\n")
    }

    private var transientCapacity: Int { 3 - (repair == nil ? 0 : 1) - (visitor == nil ? 0 : 1) }

    private mutating func fitLines() {
        while visible.count > transientCapacity { waiting.insert(visible.removeLast(), at: 0) }
        while visible.count < transientCapacity && !waiting.isEmpty { visible.append(waiting.removeFirst()) }
    }

    private func soundText(_ text: String, _ dx: Double, _ dy: Double) -> String {
        let arrow = direction(dx, dy)
        return arrow.isEmpty ? "[\(text)]" : "[\(text) \(arrow)]"
    }

    private func direction(_ dx: Double, _ dy: Double) -> String {
        guard hypot(dx, dy) >= 0.5 else { return "" }
        let angle = atan2(-dy, dx)
        let octant = (Int((angle / (.pi / 4)).rounded()) + 8) % 8
        return ["→", "↗", "↑", "↖", "←", "↙", "↓", "↘"][octant]
    }
}
