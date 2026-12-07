import Darwin
import Foundation
import MarrowSim
import QuartzCore
import UIKit
import os

/// Driven by the render loop; no timers or user interaction are required.
final class VisionAutoBench {
    enum Action { case none, measure, mode(VisionSpikeMode), done }
    static let logger = Logger(subsystem: "io.github.phill.marrowstation", category: "AutoBench")
    let runToken = SpikeLaunch.runToken
    private var drain = VisionBenchDrain()
    private var draining = false
    private let order: [VisionSpikeMode] = [.off, .shader, .fallback]
    private let fast = ProcessInfo.processInfo.environment["MARROW_AUTOBENCH_FAST"] == "1"
    private var index = 0
    private var started = CACurrentMediaTime()
    private(set) var measuring = false
    private var fps: [Double] = []
    private var gpu: [Double] = []
    private var cpu: [Double] = []
    private var field: [Double] = []
    private var fill: [Double] = []
    private var failures = 0
    private var fresh = true
    private var results: [String: VisionBenchSummary] = [:]

    func recordCPU(_ value: Double, field: Double, fill: Double) {
        guard measuring else { return }
        cpu.append(value)
        self.field.append(field)
        self.fill.append(fill)
    }

    func admit(_ id: Int) -> Bool {
        measuring && drain.admit(id)
    }

    private func log(_ message: String) {
        let line = "AUTOBENCH \(message) run=\(runToken) build=\(Self.buildSHA)"
        Self.logger.notice("\(line, privacy: .public)")
        // simctl --stderr also captures the same public message for CI.
        NSLog("%@", line)
    }

    func recordGPU(id: Int, _ value: Double, succeeded: Bool) {
        guard drain.complete(id) else { return }
        if !succeeded { failures += 1 }
        if succeeded && value.isFinite && value > 0 { gpu.append(value) }
        else { fresh = false }
    }

    func advance(at now: Double, warmedUp: Bool, fps: Double, gpu: Double?) -> Action {
        if !measuring && !draining {
            // Keep the 90-frame warmup gate, then allow fresh samples to arrive, capped at five seconds.
            guard (warmedUp && gpu != nil) || now - started >= (fast ? 1 : 5) else { return .none }
            measuring = true
            started = now
            return .measure
        }
        if !draining {
            self.fps.append(fps)
            fresh = fresh && gpu != nil
            guard now - started >= (fast ? 1 : 10) else { return .none }
            measuring = false
            draining = true
            drain.close(at: now)
        }
        guard drain.ready(at: now) else { return .none }
        fresh = fresh && !drain.timedOut
        let mode = order[index]
        let summary = VisionBenchSummary(fps: self.fps, gpu: self.gpu, cpu: cpu, field: field, fill: fill,
                                         failedBuffers: failures, fresh: fresh)
        results[mode.rawValue] = summary
        let encoded = (try? JSONEncoder().encode(summary)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        log("\(mode.rawValue) \(encoded)")
        index += 1
        measuring = false
        draining = false
        drain = VisionBenchDrain()
        if index == order.count { return .done }
        self.fps = []; self.gpu = []; cpu = []; field = []; fill = []
        failures = 0
        fresh = true
        started = now
        return .mode(order[index])
    }

    static var buildSHA: String {
        Bundle.main.url(forResource: "build-git-sha", withExtension: "txt").flatMap {
            try? String(contentsOf: $0, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        } ?? "unknown"
    }

    func save() {
        struct Report: Encodable {
            let run_token: String
            let device_model: String
            let ios_version: String
            let build_git_sha: String
            let modes: [String: VisionBenchSummary]
            let shader_delta_ms: Double?
            let fallback_delta_ms: Double?
            let verdict: String
            let reason: String
        }
        let baseline = results["OFF"]
        func delta(_ mode: String) -> Double? {
            guard baseline?.fresh == true, results[mode]?.fresh == true,
                  let off = baseline?.frame_gpu_ms_avg, let value = results[mode]?.frame_gpu_ms_avg else { return nil }
            return value - off
        }
        let shader = results["SHADER"]!.verdict(mode: .shader, baseline: baseline)
        let fallback = results["FALLBACK"]!.verdict(mode: .fallback, baseline: baseline)
        func status(_ verdict: VisionVerdict) -> String {
            switch verdict {
            case .passWholeFrame, .passDelta: return "PASS"
            case .failFPS, .failDelta: return "FAIL"
            default: return "INCONCLUSIVE"
            }
        }
        let statuses = [status(shader), status(fallback)]
        let verdict = statuses.contains("FAIL") ? "FAIL" : (statuses.allSatisfy { $0 == "PASS" } ? "PASS" : "INCONCLUSIVE")
        var system = utsname()
        uname(&system)
        let model = withUnsafePointer(to: &system.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 256) {
                String(cString: $0)
            }
        }
        let report = Report(run_token: runToken, device_model: model, ios_version: UIDevice.current.systemVersion,
                            build_git_sha: Self.buildSHA,
                            modes: results, shader_delta_ms: delta("SHADER"), fallback_delta_ms: delta("FALLBACK"),
                            verdict: verdict, reason: "SHADER: \(shader.text); FALLBACK: \(fallback.text)")
        do {
            let directory = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask,
                                                       appropriateFor: nil, create: true)
            let stamp = ISO8601DateFormatter().string(from: Date())
            let path = directory.appendingPathComponent("autobench-\(stamp).json")
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            var object = try JSONSerialization.jsonObject(with: encoder.encode(report)) as! [String: Any]
            for key in ["shader_delta_ms", "fallback_delta_ms"] where object[key] == nil { object[key] = NSNull() }
            var modes = object["modes"] as! [String: [String: Any]]
            for name in modes.keys {
                for key in ["frame_gpu_ms_avg", "frame_gpu_ms_p95"] where modes[name]?[key] == nil {
                    modes[name]?[key] = NSNull()
                }
            }
            object["modes"] = modes
            let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: path, options: .atomic)
            try data.write(to: directory.appendingPathComponent("autobench-latest.json"), options: .atomic)
            log("SUMMARY \(verdict) \(report.reason)")
            log("DONE \(path.path)")
        } catch {
            log("ERROR \(error)")
        }
    }
}
