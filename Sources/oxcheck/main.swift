import Foundation
import OxKit
// oxcheck            offline checks
// oxcheck --live     also talks to the pedal: nudges reverb mix, watches notifications, restores it
setbuf(stdout, nil)
let bad = OxClient.selfCheck() + (await OxClient.retryCheck())
print(bad.isEmpty ? "offline: OK" : "offline FAILED: \(bad)")
guard CommandLine.arguments.contains("--live") else { exit(bad.isEmpty ? 0 : 1) }
final class Log: @unchecked Sendable { let l = NSLock(); var e: [String] = []; func add(_ s: String) { l.lock(); e.append(s); l.unlock() }; func take() -> [String] { l.lock(); defer { e = []; l.unlock() }; return e } }
let log = Log(), start = Date()
func t() -> String { String(format: "%.2fs", Date().timeIntervalSince(start)) }
Task {
    do {
        guard let path = OxUSB.findPort() else { print("live: pedal not found"); exit(2) }
        let c = try OxClient(path: path, name: "ox-stomp-check")
        c.onChange = { p, path, v in log.add("\(p) …\(path.suffix(48)) = \(String(describing: v).prefix(40))") }
        try await c.connect()
        print("firmware", try await c.get(.system, "/version/version/value") ?? "-", t())
        let dev = "/devices/" + (try await c.node(.engine, "/devices").children[0])
        var master = ""
        for b in try await c.node(.engine, dev + "/buses").children where try await c.node(.engine, dev + "/buses/" + b).properties["name"] as? String == "MASTER" { master = dev + "/buses/" + b }
        let mix = master + "/effects/effect_3/controls/mix", rig = "/panel/emperor_state/current_rig_index"
        func value() async throws -> Double { try await c.node(.engine, mix).properties["normalized_value"] as? Double ?? -1 }
        let before = try await value(), rigBefore = try await c.get(.panel, rig) as? Int ?? 0
        print("mix", before, "rig", rigBefore, t())
        for (label, sub) in [("recursive on device+panel", { try await c.subscribe(.engine, dev, recursive: true); try await c.subscribe(.panel, "/panel/emperor_state", recursive: true) }),
                             ("per control + plain panel", { try await c.subscribe(.engine, mix); try await c.subscribe(.panel, "/panel/emperor_state") })] as [(String, () async throws -> Void)] {
            try await sub(); try await Task.sleep(for: .milliseconds(200)); _ = log.take()
            try await c.set(.engine, mix + "/normalized_value", before + 0.05); try await Task.sleep(for: .milliseconds(300))
            let changed = try await value(), a = log.take()
            try await c.set(.engine, mix + "/normalized_value", before)
            try await Task.sleep(for: .milliseconds(200)); _ = log.take()
            try await c.set(.panel, rig, rigBefore == 2 ? 1 : 2); try await Task.sleep(for: .milliseconds(700)); let r = log.take()
            try await c.set(.panel, rig, rigBefore); try await Task.sleep(for: .milliseconds(700)); _ = log.take()
            print("\n[\(label)] mix→\(changed) events \(a.count)"); a.prefix(4).forEach { print("  ", $0) }
            print("  rig change events \(r.count)"); r.prefix(6).forEach { print("  ", $0) }
        }
        let after = try await value(), rigAfter = try await c.get(.panel, rig) as? Int
        print("\nrestored:", abs(after - before) < 1e-6 && rigAfter == rigBefore, "damaged frames:", c.damagedFrames, t()); await c.disconnect(); exit(0)
    } catch { print("live FAILED:", error.localizedDescription, t()); exit(1) }
}
RunLoop.main.run()
