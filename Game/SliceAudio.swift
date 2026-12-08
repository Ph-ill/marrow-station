import AVFoundation
import MarrowSim
import UIKit

/// Placeholder sound only: all buffers are synthesized here, and failure to start is non-fatal.
final class SliceAudio {
    private enum Cue: CaseIterable {
        case ambience, siren, pop, cascade, repair, relit, visitor, taken, gasp

        var duration: Double {
            switch self {
            case .ambience, .visitor: return 2
            case .repair: return 1
            case .siren: return 2.4
            case .pop: return 0.22
            case .cascade: return 1.2
            case .relit: return 0.9
            case .taken: return 0.8
            case .gasp: return 1.1
            }
        }
    }

    private let engine = AVAudioEngine()
    private let ambience = AVAudioPlayerNode()
    private let repair = AVAudioPlayerNode()
    private let visitor = AVAudioPlayerNode()
    private let effects = (0..<8).map { _ in AVAudioPlayerNode() }
    private var nextEffect = 0
    private var buffers: [Cue: AVAudioPCMBuffer] = [:]
    private var attached = false
    private var configured = false
    private var interrupted = false
    private var wantsAmbience = false
    private var repairOffset: (Double, Double)?
    private var visitorOffset: (Double, Double)?
    private var observers: [NSObjectProtocol] = []

    init() {
        if let format = AVAudioFormat(standardFormatWithSampleRate: 22_050, channels: 1) {
            for cue in Cue.allCases { buffers[cue] = Self.synthesize(cue, format: format) }
        }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.suspend()
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.resume()
        })
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] notification in
            guard let self, let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began { self.interrupted = true; self.suspend() }
            else if type == .ended {
                self.interrupted = false
                let options = AVAudioSession.InterruptionOptions(rawValue: notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                if options.contains(.shouldResume) { self.resume() }
            }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.suspend()
            self?.resume()
        })
    }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

    func start() {
        attached = true
        resume()
    }

    func stop() {
        attached = false
        suspend()
        engine.stop()
        wantsAmbience = false; repairOffset = nil; visitorOffset = nil
    }

    private func suspend() {
        // Discard old one-shots and scheduled buffers; resume only the current sim loops.
        for node in [ambience, repair, visitor] + effects { node.stop() }
        engine.pause()
    }

    private func resume() {
        guard attached, !interrupted, UIApplication.shared.applicationState == .active,
              let format = buffers[.ambience]?.format else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            // Ambient mixes with other audio and obeys the device's silent switch.
            try session.setCategory(.ambient, mode: .default)
            try session.setActive(true)
            let output = engine.outputNode.outputFormat(forBus: 0)
            guard output.sampleRate > 0, output.channelCount > 0 else { return }
            if !configured {
                for node in [ambience, repair, visitor] + effects {
                    engine.attach(node)
                    engine.connect(node, to: engine.mainMixerNode, format: format)
                }
                configured = true
            }
            if !engine.isRunning { try engine.start() }
            syncLoops()
        } catch {
            logLine("dark slice audio unavailable: \(error.localizedDescription)")
        }
    }

    /// Called for every simulation tick, not just the final tick of a rendered frame.
    func consume(_ events: [DarkSliceSoundEvent]) {
        for event in events {
            switch event {
            case .stationAmbience: wantsAmbience = true
            case .duskSiren: play(.siren)
            case let .lampSnuffed(dx, dy): play(.pop, dx: dx, dy: dy)
            case let .relayBroken(dx, dy): play(.pop, dx: dx, dy: dy)
            case let .relayFixed(dx, dy): play(.relit, dx: dx, dy: dy)
            case let .cascadeWave(dx, dy): play(.cascade, dx: dx, dy: dy)
            case let .repairStarted(dx, dy): repairOffset = (dx, dy)
            case .repairStopped: repairOffset = nil; repair.stop()
            case let .lampRelit(dx, dy): play(.relit, dx: dx, dy: dy)
            case let .visitorApproaching(dx, dy): visitorOffset = (dx, dy)
            case .visitorSilent: visitorOffset = nil; visitor.stop()
            case let .taken(dx, dy): play(.taken, dx: dx, dy: dy)
            case .wakeGasp: play(.gasp)
            }
        }
        syncLoops()
    }

    private func syncLoops() {
        guard engine.isRunning else { return }
        if wantsAmbience { ambience.volume = 0.24; loop(.ambience, on: ambience) }
        if let (dx, dy) = repairOffset {
            position(repair, dx: dx, dy: dy, volume: 0.32)
            loop(.repair, on: repair)
        }
        if let (dx, dy) = visitorOffset {
            // A continuous, monotonic distance curve makes the drone grow as the Visitor nears.
            position(visitor, dx: dx, dy: dy, volume: 0.65, falloff: 0.16)
            loop(.visitor, on: visitor)
        }
    }

    private func loop(_ cue: Cue, on node: AVAudioPlayerNode) {
        guard !node.isPlaying, let buffer = buffers[cue] else { return }
        node.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
        node.play()
    }

    private func play(_ cue: Cue, dx: Double = 0, dy: Double = 0) {
        guard engine.isRunning, let buffer = buffers[cue] else { return }
        let node = effects[nextEffect]
        nextEffect = (nextEffect + 1) % effects.count
        node.stop()
        position(node, dx: dx, dy: dy, volume: 0.55)
        node.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        node.play()
    }

    private func position(_ node: AVAudioPlayerNode, dx: Double, dy: Double, volume: Double, falloff: Double = 0.06) {
        let distance = hypot(dx, dy)
        node.pan = Float(max(-1, min(1, dx / max(3, distance))))
        node.volume = Float(volume / (1 + distance * falloff))
    }

    private static func synthesize(_ cue: Cue, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let count = Int(cue.duration * format.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        var random: UInt32 = 0x6d617272
        var filtered = 0.0
        var phase = 0.0
        for i in 0..<count {
            let t = Double(i) / format.sampleRate
            let remaining = cue.duration - t
            let envelope = min(1, t / 0.04) * min(1, remaining / 0.16)
            random = random &* 1_664_525 &+ 1_013_904_223
            let noise = Double(random) / Double(UInt32.max) * 2 - 1
            filtered += 0.08 * (noise - filtered)
            func tone(_ hz: Double) -> Double { sin(2 * .pi * hz * t) }
            let sample: Double
            switch cue {
            case .ambience:
                // Loop tones fit whole cycles in their buffers, so the joins don't click.
                sample = 0.06 * tone(60) + 0.025 * tone(120) + 0.015 * tone(180)
            case .siren:
                phase += 2 * .pi * (420 + 120 * sin(2 * .pi * t / 1.6)) / format.sampleRate
                sample = envelope * 0.24 * (sin(phase) + 0.18 * sin(phase * 2))
            case .pop:
                sample = envelope * exp(-t * 19) * (0.7 * noise + 0.3 * tone(125))
            case .cascade:
                phase += 2 * .pi * (220 - 130 * t / cue.duration) / format.sampleRate
                sample = envelope * sin(.pi * t / cue.duration) * (0.28 * sin(phase) + 0.45 * filtered)
            case .repair:
                sample = (0.12 * tone(130) + 0.05 * tone(260)) * (0.8 + 0.2 * tone(7))
            case .relit:
                sample = envelope * exp(-t * 4) * (0.22 * tone(740) + 0.12 * tone(1110))
            case .visitor:
                sample = (0.13 * tone(48) + 0.09 * tone(49) + 0.035 * tone(146)) * (0.8 + 0.2 * tone(0.5))
            case .taken:
                phase += 2 * .pi * (240 - 150 * t / cue.duration) / format.sampleRate
                sample = envelope * exp(-t * 3) * (0.32 * sin(phase) + 0.7 * filtered)
            case .gasp:
                sample = envelope * pow(max(0, sin(.pi * t / cue.duration)), 1.5) * (0.5 * filtered + 0.06 * noise)
            }
            samples[i] = Float(max(-1, min(1, sample)))
        }
        return buffer
    }
}
