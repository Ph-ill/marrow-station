import Darwin
import Foundation
import MarrowSim
import QuartzCore
import UIKit
import os

/// Driven by the render loop; no timers or user interaction are required.
final class VisionAutoBench {
    typealias Action = VisionBenchRun.Action
    static let logger = Logger(subsystem: "io.github.phill.marrowstation", category: "AutoBench")
    let runToken = SpikeLaunch.runToken
    private var run = VisionBenchRun(at: CACurrentMediaTime(),
                                    fast: ProcessInfo.processInfo.environment["MARROW_AUTOBENCH_FAST"] == "1")
    var measuring: Bool { run.measuring }

    init() { log("START OFF") }

    private func log(_ message: String) {
        let line = "AUTOBENCH \(message) run=\(runToken) build=\(Self.buildSHA)"
        Self.logger.notice("\(line, privacy: .public)")
        NSLog("%@", line) // simctl --stderr captures this copy in CI.
    }

    func recordCPU(_ value: Double, field: Double, fill: Double) {
        run.recordCPU(value, field: field, fill: fill)
    }
    func admit(_ id: Int) -> Bool { run.admit(id) }
    func recordGPU(id: Int, _ value: Double, succeeded: Bool) {
        run.recordGPU(id: id, value, succeeded: succeeded)
    }
    func advance(at now: Double, warmedUp: Bool, fps: Double, gpu: Double?) -> Action {
        let previous = run.results
        let action = run.advance(at: now, warmedUp: warmedUp, fps: fps, gpu: gpu)
        for (mode, summary) in run.results where previous[mode] == nil {
            let encoded = (try? JSONEncoder().encode(summary)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            log("\(mode) \(encoded)")
        }
        return action
    }

    static var buildSHA: String {
        Bundle.main.url(forResource: "build-git-sha", withExtension: "txt").flatMap {
            try? String(contentsOf: $0, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        } ?? "unknown"
    }

    func save() {
        let results = run.results
        let completionTimedOut = run.completionTimedOut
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
        let verdict = completionTimedOut ? "INCONCLUSIVE" : statuses.contains("FAIL") ? "FAIL" : (statuses.allSatisfy { $0 == "PASS" } ? "PASS" : "INCONCLUSIVE")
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
                            verdict: verdict, reason: (completionTimedOut ? "GPU completion drain timed out; " : "") + "SHADER: \(shader.text); FALLBACK: \(fallback.text)")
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
