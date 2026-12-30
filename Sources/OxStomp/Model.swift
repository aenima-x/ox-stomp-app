import Foundation
import OxKit

struct Control: Equatable {
    var path: String
    var name: String
    var normalized: Double
    var text: String
    var options: [String]
    var index: Int { options.count < 2 ? 0 : Int((normalized * Double(options.count - 1)).rounded()) }
    var isOn: Bool { normalized > 0.5 }

    /// The pedal's own text, tidied: some values arrive as raw numbers, such as "0.00800005" or "-5.96e-08".
    var shown: String {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return "–" }
        if t.hasPrefix("-0.0 ") { return String(t.dropFirst()) }
        guard let v = Double(t), t.contains("e") || (t.split(separator: ".").last?.count ?? 0) > 2 else { return t }
        return String(format: "%.2f", abs(v) < 0.005 ? 0 : v)
    }
    /// For pan and balance, which the pedal gives from -1 to 1. Written like its delay and reverb: "30 L".
    var side: String {
        let v = Int((normalized * 200 - 100).rounded())
        return v == 0 ? "C" : "\(abs(v)) \(v < 0 ? "L" : "R")"
    }

    init?(path: String, _ p: [String: Any]) {
        guard let n = p["normalized_value"] as? Double else { return nil }
        self.path = path
        normalized = n
        name = p["name"] as? String ?? ""
        text = (p["string_value"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        options = (p["string_values"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespaces) }
    }
}

struct Preset: Identifiable, Hashable {
    let id: String
    let title: String
    /// The name as stored, with the cabinet and microphones in it.
    let rawName: String
    /// Factory presets are read-only.
    let isUser: Bool

    init(uid: String, rawName: String, isUser: Bool = false) {
        id = uid
        self.rawName = rawName
        self.isUser = isUser
        title = Preset.clean(rawName)
    }
    /// "000000_4x12 Green Punch 1_cab20_mic5_mic4" -> "4x12 Green Punch 1"
    static func clean(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"^\d{6}_|_cab\d+_mic\d+_mic\d+(_\d+)?$"#, with: "", options: .regularExpression)
    }
    /// The way the pedal's own presets are named; `index` is the number at the front.
    static func stored(_ title: String, index: String = "000000", cab: Int, mics: [Int]) -> String { "\(index)_\(title)_cab\(cab)_mic\(mics[0])_mic\(mics[1])" }
    /// What the user typed, without anything that can't be in a file name.
    static func tidy(_ typed: String) -> String {
        let plain = String(typed.unicodeScalars.map { "/\\:".unicodeScalars.contains($0) ? "-" : CharacterSet.controlCharacters.contains($0) ? " " : Character($0) })
        return String(plain.trimmingCharacters(in: .whitespaces).drop { $0 == "." }.prefix(40)).trimmingCharacters(in: .whitespaces)
    }
}

struct Bank: Identifiable {
    static let knob = "RIG Knob", user = "Your Presets"
    let id: String
    let presets: [Preset]
}

@MainActor
final class OxModel: ObservableObject {
    enum Status: Equatable { case searching, loading, connected, failed(String) }

    @Published private(set) var status = Status.searching
    @Published private(set) var controls: [String: Control] = [:]
    @Published private(set) var bypassed = true
    @Published private(set) var cab = 0
    @Published private(set) var mics = [0, 0]
    @Published private(set) var banks: [Bank] = []
    @Published private(set) var currentPreset = ""
    @Published private(set) var currentPresetName = ""
    @Published private(set) var firmware = ""
    @Published var notice: String? { didSet { if let notice, !notice.isEmpty { notices.append(notice); Log.add("shown: \(notice)") } } }
    /// Every warning shown so far, also the ones already dismissed.
    private(set) var notices: [String] = []
    @Published var search = ""
    /// Whether the preset column is showing. Remembered between launches.
    @Published private(set) var showsPresets = UserDefaults.standard.object(forKey: "showsPresets") as? Bool ?? true
    func togglePresets() {
        showsPresets.toggle()
        if ProcessInfo.processInfo.environment["OX_DEMO"] == nil { UserDefaults.standard.set(showsPresets, forKey: "showsPresets") }
    }
    @Published var tab = Tab.cab
    @Published var eqTarget = EQTarget.master

    enum Tab: String, CaseIterable { case cab = "Cab & Mics", eq = "EQ", comp = "Compressor", delay = "Delay", reverb = "Reverb", pedal = "Assign" }
    enum EQTarget: String, CaseIterable {
        case mic1 = "Mic 1", mic2 = "Mic 2", room = "Room", master = "Master" // in the mixer's order
        var prefixes: [String] {
            switch self {
            case .master: return ["MASTER/effect_0/"]
            case .mic1: return ["AUX 1/effect_1/"]
            case .mic2: return ["AUX 2/effect_1/"]
            case .room: return ["AUX 3/effect_1/", "AUX 4/effect_1/"]
            }
        }
    }

    @Published var footswitchMode = 0
    /// Position on the RIG knob (from 0) of rigs A, B, C and D, and what the six positions hold.
    @Published var rigSlots: [Int] = []
    @Published var rigKnob: [Preset] = []
    /// The position the pedal is on (from 0).
    @Published private(set) var rigPosition = 0

    /// True once something has changed since the preset was loaded or saved.
    @Published private(set) var edited = false
    @Published private(set) var saving = false
    /// The name in the file the current sound came from, until it's saved or another preset is loaded.
    @Published private(set) var imported = ""
    /// It came from New Preset instead of a file.
    @Published private(set) var isNew = false
    /// The only channels heard, if there are any. The pedal's own solo can't do it, so the app mutes the others.
    @Published private(set) var solo: Set<String> = []
    /// The channels the user had muted, while there is a solo: the pedal's mutes are doing its work.
    private var ownMutes: Set<String> = []
    private var muteWrites = 0
    /// The question on screen, if any, and the name being typed in it.
    @Published var prompt: Prompt?
    @Published var draftName = ""
    enum Prompt: Equatable { case saveAs, replace(Preset), rename(Preset), delete(Preset), assign(Preset, Int), importFile, new }
    private var settledAt = Date.distantPast
    private var known: [String: Preset] = [:]
    private var knobRead = 0
    /// Every preset on the pedal, by id.
    private var catalog: [String: Preset] = [:]

    private var client: OxClient?
    private var device = ""
    private var keyByPath: [String: String] = [:]
    private var editing: Set<String> = []
    private var dirty: Set<String> = []
    private var panelDirty = false, presetDirty = false, knobDirty = false
    private var refreshing = false
    private var outbox: [String: Double] = [:]
    private var sending = false
    private static let panel = "/panel/emperor_state"
    private static let tracing = ProcessInfo.processInfo.environment["OX_DEBUG"] != nil

    init() {
        let env = ProcessInfo.processInfo.environment
        if let file = env["OX_DEMO"] { loadDemo(file) } else { Task { await watch() } }
    }

    /// Developer aid: OX_DEMO=research/nodes.json shows recorded values without touching the pedal.
    private func loadDemo(_ file: String) {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: file)),
              let nodes = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else { return }
        for (path, p) in nodes {
            let parts = path.split(separator: "/").map(String.init)
            if p["type"] as? String == "device" { currentPreset = p["preset_uid"] as? String ?? ""; currentPresetName = Preset.clean(p["preset_name"] as? String ?? "") }
            guard parts.count > 6, parts[0] == "devices", parts[parts.count - 2] == "controls",
                  let channel = nodes["/" + parts[0..<4].joined(separator: "/")]?["name"] as? String, let c = Control(path: path, p) else { continue }
            controls["\(channel)/\(parts[4] == "outputs" ? "out" : parts[5])/\(parts.last!)"] = c
        }
        let all = nodes.values.filter { $0["type"] as? String == "preset" && ($0["preset_name"] as? String)?.contains("_cab") == true }
            .map { Preset(uid: $0["uid"] as? String ?? "", rawName: $0["preset_name"] as? String ?? "", isUser: $0["factory"] as? Bool == false) }.sorted { $0.title < $1.title }
        let ordered = all.filter { $0.id == currentPreset } + all.filter { $0.id != currentPreset }
        banks = [Bank(id: Bank.knob, presets: Array(ordered.prefix(6))), Bank(id: Bank.user, presets: all.filter(\.isUser)), Bank(id: "Other Presets", presets: ordered.dropFirst(6).filter { !$0.isUser })]
        cab = controls["AUX 1/effect_0/cab"]?.index ?? 0
        mics = [1, 2].map { controls["AUX \($0)/effect_0/mic"]?.index ?? 0 }
        rigKnob = banks[0].presets; rigSlots = [3, 1, 2, 3]; footswitchMode = 5; bypassed = false; firmware = "demo"; status = .connected
        if ProcessInfo.processInfo.environment["OX_DEMO_USER"] != nil, let p = all.first(where: \.isUser) { currentPreset = p.id; currentPresetName = p.title; edited = true }
    }

    // MARK: Connection

    /// Looks for the pedal for as long as the app runs, and reconnects after unplugging.
    private func watch() async {
        while !Task.isCancelled {
            if client == nil {
                if let path = OxUSB.findPort() { await connect(path) }
                else if status != .searching { status = .searching }
            }
            try? await Task.sleep(for: .seconds(client == nil ? 1.5 : 1))
        }
    }

    private func connect(_ path: String) async {
        status = .loading
        do {
            let c = try OxClient(path: path, name: "ox-stomp-app")
            client = c
            c.onChange = { [weak self] port, path, _ in Task { @MainActor in self?.changed(port, path) } }
            c.onDisconnect = { [weak self, weak c] in Task { @MainActor in self?.lost(c) } }
            try await c.connect()
            try await load(c)
            checkSolo()
            status = .connected
            notice = nil
        } catch {
            client?.close(); client = nil
            status = .failed(error.localizedDescription)
            try? await Task.sleep(for: .seconds(2))
        }
    }

    /// A solo ends here, or the other channels would stay muted.
    func shutdown() async {
        let c = client
        client = nil
        if let c { try? await endSolo(c) }
        await c?.disconnect()
    }

    private func lost(_ c: OxClient?) {
        guard c === client else { return }
        client = nil
        controls = [:]; keyByPath = [:]; dirty = []; outbox = [:]; editing = []
        status = .searching
    }

    private func load(_ c: OxClient) async throws {
        firmware = ((try? await c.get(.system, "/version/version/value")) as? String ?? "").components(separatedBy: "-").first ?? ""
        guard let id = try await c.node(.engine, "/devices").children.first else { throw OxError.unexpected("no device") }
        device = id
        let root = "/devices/" + id
        try await c.subscribe(.engine, root, recursive: true)
        try await c.subscribe(.panel, Self.panel, recursive: true)

        // Which effect slots matter, by the pedal's own channel names.
        let wanted = ["SLOT 1": [0], "SLOT 2": [0], "AUX 1": [0, 1], "AUX 2": [0, 1], "AUX 3": [0, 1], "AUX 4": [0, 1], "MASTER": [0, 1, 2, 3]]
        var loaded: [String: Control] = [:]
        for kind in ["tracks", "buses"] {
            for channel in try await c.node(.engine, "\(root)/\(kind)").children {
                let base = "\(root)/\(kind)/\(channel)"
                guard let name = try await c.node(.engine, base).properties["name"] as? String, let slots = wanted[name] else { continue }
                let folders = slots.map { ("effect_\($0)", "\(base)/effects/effect_\($0)/controls") } + [("out", "\(base)/outputs/main/controls")]
                for (label, folder) in folders {
                    for child in try await c.node(.engine, folder).children {
                        let path = "\(folder)/\(child)", key = "\(name)/\(label)/\(child)"
                        if let control = Control(path: path, try await c.node(.engine, path).properties) {
                            loaded[key] = control; keyByPath[path] = key
                        }
                    }
                }
            }
        }
        controls = loaded
        try await refreshPanel(c)
        try await refreshPreset(c)
        try await loadPresets(c)
    }

    private func loadPresets(_ c: OxClient) async throws {
        var factory: [Bank] = []
        if let text = try await c.get(.panel, Self.panel + "/rig_sets/value") as? String,
           let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] {
            factory = (json["banks"] as? [[String: Any]] ?? []).map { b in
                Bank(id: b["name"] as? String ?? "", presets: (b["slots"] as? [[String: Any]] ?? []).compactMap {
                    guard let u = $0["preset_uid"] as? String, let n = $0["preset_name"] as? String else { return nil }
                    return Preset(uid: u, rawName: n)
                })
            }
        }
        let listed = Set(factory.flatMap(\.presets).map(\.id)), folder = "/presets/devices/ox-stomp/presets"
        let factoryNames = Dictionary(factory.flatMap(\.presets).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var others: [Preset] = []
        for uid in try await c.node(.engine, folder).children where !listed.contains(uid) {
            if known[uid] == nil {
                let p = try await c.node(.engine, "\(folder)/\(uid)").properties
                if let n = p["preset_name"] as? String { known[uid] = Preset(uid: uid, rawName: n, isUser: p["factory"] as? Bool == false) }
            }
            if let p = known[uid] { others.append(p) }
        }
        others.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        catalog = factoryNames.merging(others.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        banks = [Bank(id: Bank.knob, presets: rigKnob)] + [Bank(id: Bank.user, presets: others.filter(\.isUser)), Bank(id: "Other Presets", presets: others.filter { !$0.isUser })].filter { !$0.presets.isEmpty } + factory
        try await refreshKnob(c)
    }

    /// What the six positions of the RIG knob hold right now.
    private func refreshKnob(_ c: OxClient) async throws {
        knobRead += 1
        let mine = knobRead
        var all: [Preset] = []
        for i in 1...6 {
            let uid = try await c.get(.panel, "\(Self.panel)/rig_uid_\(i)/value") as? String ?? ""
            if !uid.isEmpty, catalog[uid] == nil, let p = try? await c.node(.engine, "/presets/devices/ox-stomp/presets/\(uid)").properties, let n = p["preset_name"] as? String {
                catalog[uid] = Preset(uid: uid, rawName: n, isUser: p["factory"] as? Bool == false) // made elsewhere since
            }
            all.append(catalog[uid] ?? Preset(uid: "", rawName: "–"))
        }
        guard mine == knobRead else { return } // a later reading has newer values
        if all != rigKnob { rigKnob = all }
        if let i = banks.firstIndex(where: { $0.id == Bank.knob }), banks[i].presets != all { banks[i] = Bank(id: Bank.knob, presets: all) }
    }

    var visibleBanks: [Bank] {
        guard !search.isEmpty else { return banks }
        return banks.filter { $0.id != Bank.knob }.compactMap { b in // those are in the other lists too
            let hits = b.presets.filter { $0.title.localizedCaseInsensitiveContains(search) }
            return hits.isEmpty ? nil : Bank(id: b.id, presets: hits)
        }
    }

    // MARK: Changes coming from the pedal

    private(set) var eventTally: [String: Int] = [:]

    private func changed(_ port: Int, _ path: String) {
        if Self.tracing { eventTally["\(port) \(path.split(separator: "/").first ?? "-")", default: 0] += 1 }
        if path.hasPrefix(Self.panel) { panelDirty = true; if path.contains("/rig_uid_") { knobDirty = true } }
        else if path.hasPrefix("/devices/") {
            if path.hasPrefix("/devices/\(device)/preset_") { presetDirty = true }
            else if let r = path.range(of: "/controls/") {
                let end = path[r.upperBound...].firstIndex(of: "/") ?? path.endIndex
                if let key = keyByPath[String(path[..<end])] { dirty.insert(key) }
            }
        }
        guard !refreshing, panelDirty || presetDirty || !dirty.isEmpty else { return }
        refreshing = true
        Task { await refresh() }
    }

    private func refresh() async {
        defer { refreshing = false }
        var failures = 0
        while let c = client, panelDirty || presetDirty || !dirty.isEmpty {
            try? await Task.sleep(for: .milliseconds(25)) // let bursts settle
            var keys = dirty
            let panel = panelDirty, preset = presetDirty, knob = knobDirty, started = Date(), writes = muteWrites, active = currentPreset
            dirty = []; panelDirty = false; presetDirty = false; knobDirty = false
            do {
                if panel { try await refreshPanel(c) }
                if knob { try await refreshKnob(c) }
                if preset { try await refreshPreset(c) }
                if !solo.isEmpty, !saving, currentPreset != active { solo = []; ownMutes = []; keys.formUnion(Self.muteKeys) } // its mutes came with it
                var fresh: [String: Control] = [:]
                for key in keys {
                    guard let path = controls[key]?.path else { continue }
                    fresh[key] = Control(path: path, try await c.node(.engine, path).properties)
                }
                guard c === client else { return }
                var next = controls, overruled = false
                for (key, var control) in fresh {
                    if editing.contains(key) || outbox[key] != nil, let mine = controls[key] { control.normalized = mine.normalized }
                    if !solo.isEmpty, Self.muteKeys.contains(key), let old = controls[key] {
                        if saving || writes != muteWrites { continue } // read before the solo's own mutes were sent
                        if old.isOn != control.isOn { overruled = true }
                    }
                    if let old = controls[key], !key.hasSuffix("/mute"), abs(old.normalized - control.normalized) > 1e-4, Date().timeIntervalSince(settledAt) > 1.5 { edited = true }
                    next[key] = control
                }
                if next != controls { controls = next }
                if overruled { solo = []; ownMutes = [] } // something else changed the mutes: what the pedal has now stands
                failures = 0
                let took = Date().timeIntervalSince(started)
                if Self.tracing, took > 0.4 { print("[model] slow refresh \(String(format: "%.2f", took))s for \(keys.count) controls") }
            } catch {
                // Nothing may be forgotten here, or the window would show stale values.
                guard c === client else { return }
                dirty.formUnion(keys); panelDirty = panelDirty || panel; presetDirty = presetDirty || preset; knobDirty = knobDirty || knob
                failures += 1
                if Self.tracing { print("[model] refresh failed (\(failures)): \(error.localizedDescription)") }
                if failures == 3 { notice = "The pedal isn't responding properly; values may be out of date." }
                if failures > 10 { c.close(); return } // reconnects from scratch
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func refreshPanel(_ c: OxClient) async throws {
        func value(_ k: String) async throws -> Any? { try await c.get(.panel, "\(Self.panel)/\(k)/value") }
        if let v = try await value("bypassed") as? Bool, v != bypassed { bypassed = v }
        if let v = try await value("current_cab_selection") as? Int, v != cab { cab = v }
        if let v = try await value("right_footswitch_mode") as? Int, v != footswitchMode { footswitchMode = v }
        if let v = try await value("current_rig_index") as? Int, v != rigPosition { rigPosition = v }
        var slots: [Int] = []
        for k in ["A", "B", "C", "D"] { slots.append(try await value("rig_\(k)_index") as? Int ?? -1) }
        if slots != rigSlots { rigSlots = slots }
        if let a = try await value("current_mic1_selection") as? Int, let b = try await value("current_mic2_selection") as? Int, mics != [a, b] { mics = [a, b] }
    }

    private func refreshPreset(_ c: OxClient) async throws {
        let p = try await c.node(.engine, "/devices/" + device).properties
        let uid = p["preset_uid"] as? String ?? ""
        if uid != currentPreset { settled(); imported = ""; isNew = false }
        currentPreset = uid
        // After renaming, the pedal keeps the old name here until the preset is loaded again.
        currentPresetName = known[uid]?.title ?? Preset.clean(p["preset_name"] as? String ?? "")
    }

    // MARK: Changes made by the user

    static let panA = "MASTER/effect_2/pan_a", panB = "MASTER/effect_2/pan_b", panLink = "MASTER/effect_2/pan_link"
    /// Controls of the delay that the pedal changes by itself after another one is written. It doesn't announce that
    /// to the client that wrote, so they are read back. Each mode has its own longest time, and linked times move together.
    static let followers: [String: [String]] = {
        let p = "MASTER/effect_2/", times = [timeA, timeB], pans = [panA, panB]
        return [panLink: pans, panA: pans, timeLink: times, times[0]: times, times[1]: times,
                p + "mode": times + [p + "recirc", p + "rate", p + "depth"], p + "sync": times + [p + "rate"], p + "rate": [p + "depth"]] // with the rate off, the depth reads "--"
    }()
    static let timeA = "MASTER/effect_2/delay_a", timeB = "MASTER/effect_2/delay_b", timeLink = "MASTER/effect_2/link"
    /// With the delay's pan link on, the pedal mirrors Pan A in Pan B, and ignores whatever is sent to B without saying so.
    private func mirror(of key: String) -> String? {
        guard key == Self.panA || key == Self.panB, controls[Self.panLink]?.isOn == true else { return nil }
        return key == Self.panA ? Self.panB : Self.panA
    }

    func setEditing(_ keys: [String], _ on: Bool) {
        var keys = keys + keys.compactMap(mirror)
        if controls[Self.timeLink]?.isOn == true, keys.contains(where: { $0 == Self.timeA || $0 == Self.timeB }) { keys += [Self.timeA, Self.timeB] }
        if on { editing.formUnion(keys) } else { editing.subtract(keys); dirty.formUnion(keys); changed(0, "") }
    }

    /// Writes one value to every linked control. Only the latest value of each is kept while sending.
    func set(_ keys: [String], _ value: Double, edits: Bool = true) {
        let v = min(max(value, 0), 1)
        for k in keys where controls[k] != nil {
            let old = controls[k]?.normalized
            controls[k]!.normalized = v
            if let old, k == Self.timeA || k == Self.timeB, controls[Self.timeLink]?.isOn == true, let a = controls[Self.timeA]?.normalized, let b = controls[Self.timeB]?.normalized {
                // Linked times move together and keep their proportion. Only A is sent: the official app doesn't let B be moved either.
                func follow(_ other: Double) -> Double { old < 1e-4 ? v : min(other * v / old, 1) }
                if k == Self.timeA { controls[Self.timeB]!.normalized = follow(b) } else { controls[Self.timeA]!.normalized = follow(a) }
                outbox[Self.timeA] = controls[Self.timeA]!.normalized
            } else if let other = mirror(of: k) { controls[other]?.normalized = 1 - v; outbox[Self.panA] = k == Self.panA ? v : 1 - v } else { outbox[k] = v }
        }
        if edits { edited = true }
        guard !sending else { return }
        sending = true
        Task {
            defer { sending = false }
            while let c = client, let (key, v) = outbox.first {
                outbox[key] = nil
                guard let path = controls[key]?.path else { continue }
                await attempt { try await c.set(.engine, path + "/normalized_value", v) }
                if outbox[key] == nil, let others = Self.followers[key] { dirty.formUnion(others.filter { controls[$0] != nil }); changed(0, "") }
            }
        }
    }

    func choose(_ keys: [String], _ index: Int) {
        guard let n = keys.first.flatMap({ controls[$0]?.options.count }), n > 1 else { return }
        set(keys, Double(index) / Double(n - 1))
    }

    /// The compressor has no power control of its own. As on a real 1176, its meter switch does it: OFF, +4, +8 or GR.
    var compressorOn: Bool { (controls[Self.compressorSwitch]?.index ?? 0) > 0 }
    func setCompressor(_ on: Bool) { if on != compressorOn { choose([Self.compressorSwitch], on ? 3 : 0) } }
    // MARK: Mutes and solos

    /// The microphones and the two sides of the room: the channels that can be muted or in solo.
    static let soloChannels = (1...4).map { "AUX \($0)" }
    static let muteKeys = soloChannels.map(muteOf)
    static func muteOf(_ channel: String) -> String { channel + "/out/mute" }
    private func isSilent(_ channel: String) -> Bool { controls[Self.muteOf(channel)]?.isOn == true }
    /// What the user muted, which isn't what the pedal has while there is a solo.
    func isMuted(_ channel: String) -> Bool { solo.isEmpty ? isSilent(channel) : ownMutes.contains(channel) }

    /// Takes channels into the solo or out of it. It's for listening: it isn't an edit, and it's never saved.
    func setSolo(_ channels: [String], _ on: Bool) {
        let own = Set(Self.soloChannels.filter(isMuted)), asked = Set(channels).intersection(Self.soloChannels)
        ownMutes = own
        solo = on ? solo.union(asked) : solo.subtracting(asked)
        putMutes()
    }

    /// Muting a channel in solo takes it out of the solo.
    func setMute(_ channels: [String], _ on: Bool) {
        guard !solo.isEmpty else { return set(channels.map(Self.muteOf), on ? 1 : 0) }
        if on { ownMutes.formUnion(channels); solo.subtract(channels) } else { ownMutes.subtract(channels) }
        edited = true
        putMutes()
    }

    /// What the pedal must have for the solo to be heard, or for the user's own mutes if there is none.
    private var silenced: Set<String> { solo.isEmpty ? ownMutes : Set(Self.soloChannels).subtracting(solo) }
    private func putMutes() {
        muteWrites += 1
        for on in [false, true] { // first what is going to be heard, so that the sound isn't cut
            let keys = Self.soloChannels.filter { silenced.contains($0) == on && isSilent($0) != on }.map(Self.muteOf)
            if !keys.isEmpty { set(keys, on ? 1 : 0, edits: false) }
        }
    }
    private func writeMutes(_ c: OxClient, _ silent: Set<String>) async throws {
        for channel in Self.soloChannels {
            if let path = controls[Self.muteOf(channel)]?.path { try await c.set(.engine, path + "/normalized_value", silent.contains(channel) ? 1.0 : 0.0) }
        }
    }

    /// Puts the user's own mutes back and waits for it.
    private func endSolo(_ c: OxClient) async throws {
        guard !solo.isEmpty else { return }
        for key in Self.muteKeys { outbox[key] = nil }
        muteWrites += 1
        try await writeMutes(c, ownMutes)
        for channel in Self.soloChannels { controls[Self.muteOf(channel)]?.normalized = ownMutes.contains(channel) ? 1 : 0 }
        solo = []; ownMutes = []
    }

    /// After plugging the cable back: the solo goes on if the pedal still has its mutes.
    private func checkSolo() {
        if !solo.isEmpty, Self.soloChannels.contains(where: { isSilent($0) != silenced.contains($0) }) { solo = []; ownMutes = [] }
    }

    static let compressorSwitch = "MASTER/effect_1/meter"

    func setFootswitchMode(_ i: Int) { footswitchMode = i; panelSet("right_footswitch_mode", i) }
    func setBypass(_ on: Bool) { bypassed = on; panelSet("bypassed", on) }
    func setCab(_ i: Int) { cab = i; edited = true; panelSet("current_cab_selection", i) }
    func setMic(_ mic: Int, _ i: Int) { mics[mic] = i; edited = true; panelSet("current_mic\(mic + 1)_selection", i) }

    private func panelSet(_ key: String, _ value: Any) {
        guard let c = client else { return }
        Task { await attempt { try await c.set(.panel, "\(Self.panel)/\(key)", value) } }
    }

    func load(_ preset: Preset) {
        guard let c = client, !preset.id.isEmpty else { return } // choosing the active preset again discards edits
        let device = device
        settledAt = .distantFuture // what changes while loading isn't an edit
        Task {
            defer { settled() }
            await attempt {
                try await endSolo(c)
                let keepBypass = bypassed
                try await c.loadPreset(uid: preset.id, device: device)
                imported = ""; isNew = false
                guard keepBypass else { return }
                // Loading un-mutes the output even in bypass, and re-sending "true" is ignored,
                // so switch it off and on again.
                try await Task.sleep(for: .milliseconds(150))
                try await c.set(.panel, Self.panel + "/bypassed", false)
                try await c.set(.panel, Self.panel + "/bypassed", true)
            }
        }
    }

    private func settled() { edited = false; settledAt = Date() }

    // MARK: Saving presets

    /// The active preset, if it is one the user can replace, rename or delete. A new one that isn't saved yet has nothing to do with it.
    var userPreset: Preset? { isNew ? nil : banks.first { $0.id == Bank.user }?.presets.first { $0.id == currentPreset } }

    /// The active preset, the user's or not.
    var activePreset: Preset? { isNew || currentPreset.isEmpty ? nil : banks.flatMap(\.presets).first { $0.id == currentPreset } }

    func askSaveAs() { draftName = freeTitle(imported.isEmpty ? currentPresetName : imported); prompt = .saveAs }
    func askRename(_ p: Preset) { draftName = p.title; prompt = .rename(p) }

    private func taken(_ title: String, except uid: String? = nil) -> Bool {
        banks.flatMap(\.presets).contains { $0.id != uid && $0.title.localizedCaseInsensitiveCompare(title) == .orderedSame }
    }
    private func freeTitle(_ title: String) -> String {
        let base = title.isEmpty ? "New Preset" : title
        return ([base] + (2...99).map { "\(base.prefix(36)) \($0)" }).first { !taken($0) } ?? base
    }
    /// Why the typed name can't be used, or nil if it can.
    var nameProblem: String? {
        let name = Preset.tidy(draftName)
        if name.isEmpty { return "Type a name." }
        if case .rename(let p) = prompt { return taken(name, except: p.id) ? "Another preset already has that name." : nil }
        return taken(name) ? "Another preset already has that name." : nil
    }

    func saveAs(_ typed: String) async {
        let title = Preset.tidy(typed)
        await write { c in
            guard !title.isEmpty, !self.taken(title) else { throw OxError.refused("That name can't be used, so nothing was changed.") }
            try await self.withOutputOpen(c) {
                try await self.refreshPanel(c) // the name carries the cabinet and microphones
                _ = try await c.savePresetAs(name: Preset.stored(title, cab: self.cab, mics: self.mics), device: self.device)
            }
        }
    }

    func replace(_ p: Preset) async {
        await write { c in
            guard p.id == self.currentPreset else { throw OxError.refused("Another preset was loaded in the meantime, so nothing was saved.") }
            try await self.withOutputOpen(c) {
                try await self.refreshPanel(c)
                try await c.savePreset(uid: p.id, device: self.device)
            }
            let name = Preset.stored(p.title, index: self.index(p), cab: self.cab, mics: self.mics)
            if name != p.rawName { try await c.renamePreset(uid: p.id, name: name); self.known[p.id] = nil }
        }
    }

    func rename(_ p: Preset, to typed: String) async {
        let title = Preset.tidy(typed)
        guard title != p.title else { return }
        await write(marksSaved: false) { c in
            guard !title.isEmpty, !self.taken(title, except: p.id) else { throw OxError.refused("That name can't be used, so nothing was changed.") }
            let codes = p.rawName.range(of: #"_cab\d+_mic\d+_mic\d+(_\d+)?$"#, options: .regularExpression).map { String(p.rawName[$0]) } ?? ""
            try await c.renamePreset(uid: p.id, name: "\(self.index(p))_\(title)\(codes)")
            self.known[p.id] = nil
        }
    }

    func delete(_ p: Preset) async {
        await write(marksSaved: false) { c in
            try await self.loadPresets(c) // the RIG knob may have been set up elsewhere since
            guard !self.rigKnob.contains(where: { $0.id == p.id }) else { throw OxError.refused("“\(p.title)” is on the RIG knob. Assign another preset to that position first.") }
            try await c.deletePreset(uid: p.id)
            self.known[p.id] = nil
        }
    }
    func isOnKnob(_ p: Preset) -> Bool { rigKnob.contains { $0.id == p.id } }

    // MARK: Files

    /// Asks first if the file would replace changes that aren't saved.
    func askImport() { if edited { prompt = .importFile } else { PresetFile.open(self) } }

    /// The current sound as a file. Everything is read again, so that it carries what the pedal has.
    func exportPreset() async -> (name: String, text: String)? {
        guard status == .connected, !saving else { return nil }
        var file: (name: String, text: String)?
        await attempt {
            var all = controls.filter { PresetFile.carries($0.key) }
            if let c = client {
                for _ in 0..<100 where sending || !outbox.isEmpty { try? await Task.sleep(for: .milliseconds(20)) } // knobs still on their way
                try await refreshPanel(c)
                all = try await readControls(c, Array(all.keys))
            }
            // A solo isn't part of the sound: the user's own mutes are.
            if !solo.isEmpty { for channel in Self.soloChannels { let k = Self.muteOf(channel), on = ownMutes.contains(channel) ? 1 : 0; all[k]?.normalized = Double(on); if let o = all[k]?.options, o.count > on { all[k]?.text = o[on] } } }
            let name = !imported.isEmpty ? imported : currentPresetName.isEmpty ? "Preset" : currentPresetName
            file = (name, PresetFile.write(.init(name: name, cab: cab, mics: mics, controls: all.mapValues(\.normalized)), all, firmware: firmware))
        }
        return file
    }

    private func readControls(_ c: OxClient, _ keys: [String]) async throws -> [String: Control] {
        var all: [String: Control] = [:]
        for key in keys { if let path = controls[key]?.path { all[key] = Control(path: path, try await c.node(.engine, path).properties) } }
        return all
    }

    /// Puts a file's sound on the pedal, as changes that aren't saved: no preset is touched.
    func importPreset(_ text: String) async {
        let file: PresetFile.Sound
        do { file = try PresetFile.read(text, controls) } catch { notice = error.localizedDescription; return }
        guard let left = await bring({ _ in file }) else { return }
        imported = file.name; isNew = false
        if left + file.skipped > 0 { notice = "“\(file.name)” was imported, but \(left > 0 ? left : file.skipped) of its settings \(left > 0 ? "didn't stay on the pedal" : "don't match this pedal's, and were left alone"). It may sound different." }
    }

    /// Asks first if it would replace changes that aren't saved.
    func askNew() { if edited { prompt = .new } else { Task { await newPreset() } } }

    /// Puts a neutral sound on the pedal, to start a preset from: also changes that aren't saved. The cabinet and the microphones stay.
    func newPreset() async {
        let left = await bring { c in
            if let c { try await self.refreshPanel(c) }
            return .init(name: NewPreset.name, cab: self.cab, mics: self.mics, controls: NewPreset.sound { self.controls[$0] != nil })
        }
        guard let left else { return }
        imported = NewPreset.name; isNew = true
        if left > 0 { notice = "The new preset is ready, but \(left) of its settings didn't stay on the pedal. Check it before saving." }
    }

    /// Returns how many settings the pedal didn't take, or nil if it failed. The demo has no client.
    private func bring(_ sound: @escaping (OxClient?) async throws -> PresetFile.Sound) async -> Int? {
        var begun = false, left: Int?
        if client == nil, status == .connected, let all = try? await sound(nil) {
            for (k, v) in all.controls { controls[k]?.normalized = v }
            cab = all.cab; mics = all.mics; begun = true; left = 0
        }
        await write(marksSaved: false) { c in
            let all = try await sound(c)
            try await self.endSolo(c)
            begun = true
            left = try await self.putSound(c, all)
        }
        if begun { edited = true } // even if it stopped halfway
        return left
    }

    /// Writes it with the output muted, because halfway it's neither one sound nor the other. Returns how many controls the pedal didn't take.
    private func putSound(_ c: OxClient, _ sound: PresetFile.Sound) async throws -> Int {
        let output = "MASTER/out/mute"
        guard let mute = controls[output]?.path else { throw OxError.refused("The pedal's output wasn't found, so nothing was changed.") }
        func put(_ path: String, _ v: Double) async throws { try await c.set(.engine, path + "/normalized_value", v) }
        func putAll(_ keys: [String], _ v: (String) -> Double) async throws { for k in keys { if let path = controls[k]?.path { try await put(path, v(k)) } } }
        try await put(mute, 1)
        var failure: Error?, left = Array(sound.controls.keys)
        do {
            for (k, v) in [("current_cab_selection", sound.cab), ("current_mic1_selection", sound.mics[0]), ("current_mic2_selection", sound.mics[1])] { try await c.set(.panel, "\(Self.panel)/\(k)", v) }
            let keys = left, links = PresetFile.inOrder(keys).links
            for _ in 0..<4 where !left.isEmpty { // some values settle a moment after others are written
                try await putAll(links) { _ in 0 }
                try await putAll(PresetFile.inOrder(left).rest) { sound.controls[$0]! }
                try await putAll(links) { sound.controls[$0]! }
                try await Task.sleep(for: .milliseconds(200))
                let now = try await readControls(c, controls.keys.filter { $0 != output })
                controls.merge(now) { $1 }
                left = keys.filter { k in now[k].map { !PresetFile.agrees($0, sound.controls[k]!) } ?? true }
            }
        } catch { failure = error }
        if try await c.get(.panel, Self.panel + "/bypassed/value") as? Bool != true { try await put(mute, 0) }
        if let failure { throw failure }
        return left.count
    }

    // MARK: Assigning rigs

    /// Asks first when it could load a preset over unsaved changes.
    func askAssign(_ p: Preset, to position: Int) {
        guard rigKnob.indices.contains(position), rigKnob[position].id != p.id else { return }
        // In the A / B modes the pedal may reload whichever rig is on, so any position counts.
        if edited && (position == rigPosition || footswitchMode > 1) { prompt = .assign(p, position) } else { Task { await assign(p, to: position) } }
    }

    func assign(_ p: Preset, to position: Int) async {
        await write(marksSaved: false) { c in
            try await self.loadPresets(c)
            guard (0..<6).contains(position), self.catalog[p.id] != nil else { throw OxError.refused("“\(p.title)” is no longer on the pedal, so it wasn't assigned.") }
            try await self.refreshPanel(c)
            try await self.endSolo(c) // it may load a preset
            try await c.set(.panel, "\(Self.panel)/rig_uid_\(position + 1)", p.id)
            try await Task.sleep(for: .milliseconds(500)) // the pedal loads it if that position is in use
        }
    }

    /// Chooses which position of the RIG knob rig A, B, C or D uses. It applies from the next press.
    func setRigSlot(_ slot: Int, _ position: Int) {
        guard rigSlots.indices.contains(slot), (0..<6).contains(position) else { return }
        rigSlots[slot] = position
        panelSet("rig_\(["A", "B", "C", "D"][slot])_index", position)
    }

    private func index(_ p: Preset) -> String { p.rawName.range(of: #"^\d{6}(?=_)"#, options: .regularExpression).map { String(p.rawName[$0]) } ?? "000000" }

    private func write(marksSaved: Bool = true, _ work: (OxClient) async throws -> Void) async {
        guard let c = client, !saving else { return }
        saving = true
        let wasEdited = edited, active = currentPreset
        defer { saving = false }
        for _ in 0..<100 where sending || !outbox.isEmpty { try? await Task.sleep(for: .milliseconds(20)) } // knobs still on their way
        settledAt = .distantFuture // the brief switch out of bypass isn't an edit
        var done = false
        await attempt { try await work(c); done = true }
        await attempt { try await loadPresets(c); try await refreshPreset(c); try await refreshPanel(c) }
        settled()
        if !(done && marksSaved), currentPreset == active { edited = wasEdited }
        if done && marksSaved { imported = ""; isNew = false }
        saving = false
        if !solo.isEmpty { dirty.formUnion(Self.muteKeys); changed(0, "") }
    }

    /// Bypass works by muting the outputs, and the mutes are part of what gets saved: a preset saved in
    /// bypass would load silent. So the pedal is switched on for a moment, and nothing is saved unless it was.
    /// With a solo on, the user's own mutes are put back meanwhile, for the same reason.
    private func withOutputOpen(_ c: OxClient, _ work: () async throws -> Void) async throws {
        guard let mute = controls["MASTER/out/mute"]?.path else { throw OxError.refused("The pedal's output wasn't found, so nothing was saved.") }
        func open() async throws -> Bool { try await c.node(.engine, mute).properties["normalized_value"] as? Double == 0 }
        let wasBypassed = try await c.get(.panel, Self.panel + "/bypassed/value") as? Bool ?? bypassed
        var failure: Error?
        do {
            if wasBypassed { try await c.set(.panel, Self.panel + "/bypassed", false) }
            var ready = false
            for _ in 0..<30 where !ready { ready = try await open(); if !ready { try await Task.sleep(for: .milliseconds(30)) } }
            guard ready else { throw OxError.refused("The pedal's output stayed muted, so nothing was saved.") }
            let soloed = !solo.isEmpty
            do {
                if soloed { try await writeMutes(c, ownMutes) }
                try await Task.sleep(for: .milliseconds(300)) // the pedal saves the values of a moment before (0 ms was too soon, 100 was enough), and the other channels follow the output
                try await work()
            } catch { failure = error }
            if soloed { try await writeMutes(c, silenced) }
        } catch { failure = failure ?? error }
        if wasBypassed { try await c.set(.panel, Self.panel + "/bypassed", true) }
        if let failure { throw failure }
    }

    private func attempt(_ work: () async throws -> Void) async {
        do { try await work() } catch {
            notice = error.localizedDescription
            panelDirty = true; dirty.formUnion(controls.keys); changed(0, "") // show what the pedal really has
        }
    }
}

// MARK: Developer self-test

extension OxModel {
    /// Drives the pedal through the same calls the interface uses, then puts everything back.
    func selfTest() async -> [String] {
        func settle(_ ms: Int = 250) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func until(_ ok: () -> Bool) async -> Bool {
            for _ in 0..<40 { if ok() { await settle(); return ok() }; await settle(50) }
            return false
        }
        var log: [String] = []
        func check(_ what: String, _ ok: Bool) { log.append((ok ? "OK   " : "FAIL ") + what) }
        let before = controls, preset0 = currentPreset, bypass0 = bypassed, shown0 = notices.count
        let mix = "MASTER/effect_3/mix"
        let v = before[mix]?.normalized ?? 0, target = v < 0.5 ? v + 0.05 : v - 0.05, text0 = before[mix]?.text
        setEditing([mix], true); for i in 1...20 { set([mix], v + (target - v) * Double(i) / 20) }; setEditing([mix], false)
        check("slider follows", await until { abs((controls[mix]?.normalized ?? -1) - target) < 0.002 && controls[mix]?.text != text0 })
        let room = ["AUX 3/effect_0/room_mic", "AUX 4/effect_0/room_mic"], r = ((controls[room[0]]?.index ?? 0) + 1) % 6
        choose(room, r)
        check("room mic on both channels", await until { room.allSatisfy { controls[$0]?.index == r } })
        let m = (mics[1] + 1) % 6; setMic(1, m)
        check("mic 2: panel and effect agree", await until { mics[1] == m && controls["AUX 2/effect_0/mic"]?.index == m })
        let k = (cab + 1) % 22; setCab(k)
        check("cab reaches all four channels", await until { cab == k && ["AUX 1/effect_0/cab", "AUX 2/effect_0/cab", "AUX 3/effect_0/cabinet", "AUX 4/effect_0/cabinet"].allSatisfy { controls[$0]?.index == k } })
        let mutes0 = await pedalMutes()
        func own() -> String { Self.soloChannels.map { isMuted($0) ? "1" : "0" }.joined() }
        setSolo(["AUX 2"], true); await settle(500); var now = await pedalMutes()
        check("solo: the pedal mutes the others", now == "1011" && own() == mutes0)
        setSolo(["AUX 3", "AUX 4"], true); await settle(500); now = await pedalMutes()
        check("two in solo", now == "1000")
        setSolo(Self.soloChannels, false); await settle(500); now = await pedalMutes()
        check("solo off: the mutes are as before", now == mutes0 && own() == mutes0)
        let feet = footswitchMode, other = feet == 3 ? 1 : 3
        func pedalMode() async -> Int? { try? await client?.get(.panel, Self.panel + "/right_footswitch_mode/value") as? Int }
        setFootswitchMode(other); await settle(700); let changed = await pedalMode()
        setFootswitchMode(feet); await settle(700); let back = await pedalMode()
        check("footswitch mode \(feet) -> \(other) -> \(feet)", changed == other && back == feet && footswitchMode == feet)
        let all = banks.flatMap(\.presets), muted = { self.controls["MASTER/out/mute"]?.isOn }
        if let other = all.first(where: { $0.id != preset0 }) {
            load(other)
            check("load preset \(other.title)", await until { currentPreset == other.id && currentPresetName == other.title })
        }
        setBypass(false); check("bypass off opens the output", await until { !bypassed && muted() == false })
        setBypass(true); check("bypass on mutes the output", await until { bypassed && muted() == true })
        await panTest(check)
        await saveTest(check)
        await assignTest(check)
        await fileTest(check)
        if let p = all.first(where: { $0.id == preset0 }) { load(p); await settle(600) }
        check("loading in bypass stays muted", await until { currentPreset == preset0 && bypassed && muted() == true })
        setBypass(bypass0); await settle(400)
        // Judge by the pedal itself, not by this window's copy.
        var left: [String] = []
        for pass in 0..<4 { // some values settle a moment after others are written
            left = []
            for (key, was) in before {
                guard let c = client, let now = try? await c.node(.engine, was.path).properties["normalized_value"] as? Double, abs(now - was.normalized) < 1e-4 else { left.append(key); continue }
            }
            if left.isEmpty { break }
            if pass < 3 { log.append("     restoring \(left.count): \(left.prefix(3))"); left.forEach { set([$0], before[$0]!.normalized) }; await settle(500) }
        }
        check("everything restored on the pedal \(left.prefix(4))", left.isEmpty && currentPreset == preset0 && bypassed == bypass0)
        check("window matches the pedal", before.allSatisfy { abs((controls[$0.key]?.normalized ?? -1) - $0.value.normalized) < 1e-4 })
        // The three refusals this test asks for are expected; any other warning is a failure, even if it went away.
        let wanted = ["That name can't be used", "Command blocked for safety: factory preset", "is no longer on the pedal"]
        let surprises = notices.dropFirst(shown0).filter { n in !wanted.contains { n.contains($0) } }
        check("no unexpected warning (\(notices.count - shown0) shown)", surprises.isEmpty)
        surprises.forEach { log.append("     warning: \($0)") }
        notices.dropFirst(shown0).filter { !surprises.contains($0) }.forEach { log.append("     expected warning: \($0)") }
        if Self.tracing { log.append("     foreign \(client?.foreignFrames ?? 0) damaged \(client?.damagedFrames ?? 0) events by port: \(eventTally.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" })") }
        return log
    }

    /// Turns the delay's modulation depth with the rate off and on, and puts both back. It touches nothing else.
    /// Types a value for one control of each kind, in bypass, and compares with what the pedal then reads.
    func typedTest(_ file: String, _ check: (String, Bool) -> Void) async {
        guard let data = FileManager.default.contents(atPath: file), let list = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["pedal"] as? [[Any]] else { return check("can't read \(file)", false) }
        func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func pedal(_ key: String) async -> (Double, String) {
            guard let c = client, let path = controls[key]?.path, let p = try? await c.node(.engine, path).properties else { return (-1, "?") }
            return (p["normalized_value"] as? Double ?? -1, (p["string_value"] as? String ?? "?").trimmingCharacters(in: .whitespaces))
        }
        let mode = "MASTER/effect_2/mode", keys = [mode] + list.flatMap { $0[0] as? [String] ?? [] }.filter { $0 != mode } + [Self.timeA, Self.timeB], was = keys.map { controls[$0]?.normalized ?? 0 }, link0 = controls[Self.timeLink]?.normalized ?? 0, bypass0 = bypassed, shown0 = notices.count
        var wrong: [String] = []
        setBypass(true); await pause(500)
        for l in list {
            guard let k = l[0] as? [String], let text = l[1] as? String, let wanted = l[2] as? String, let c = controls[k[0]],
                  let x = k[0] == mode ? c.options.firstIndex(of: text).map({ Double($0) / Double(c.options.count - 1) }) : Typed.position(Typed.key(k[0], controls), shows: c.shown, options: c.options, text) else { wrong.append("\(l) refused"); continue }
            set(k, x); await pause(250)
            for one in k { let t = await pedal(one).1; if t != wanted, abs((Double(t) ?? .infinity) - (Double(wanted) ?? 0)) > 1e-4 { wrong.append("\(one): \(text) typed, reads \(t), not \(wanted)") } }
        }
        check("\(list.count) values typed \(wrong.joined(separator: "; "))", wrong.isEmpty && !list.isEmpty)
        set([Self.timeLink], 0); await pause(300)
        for (k, v) in zip(keys, was) { set([k], v); await pause(k == mode ? 300 : 60) } // the mode first: it changes the times
        await pause(300); set([Self.timeLink], link0); await pause(300); setBypass(bypass0); await pause(400)
        var left: [String] = []; for (k, v) in zip(keys, was) where abs(await pedal(k).0 - v) > 1e-4 { left.append(k) }
        check("typed values restored \(left)", left.isEmpty); check("no warnings", notices.count == shown0)
    }

    func depthTest(_ check: (String, Bool) -> Void) async {
        let rate = "MASTER/effect_2/rate", depth = "MASTER/effect_2/depth", before = [rate, depth].map { controls[$0]?.normalized ?? 0 }, shown0 = notices.count
        func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func pedal(_ key: String) async -> (Double, String) {
            guard let c = client, let path = controls[key]?.path, let p = try? await c.node(.engine, path).properties else { return (-1, "?") }
            return (p["normalized_value"] as? Double ?? -1, p["string_value"] as? String ?? "?")
        }
        for r in [0, 0.5] {
            set([rate], r); await pause(500)
            for target in [0.25, 0.6, 1.0] {
                setEditing([depth], true); for i in 1...20 { set([depth], target * Double(i) / 20); await pause(8) }; setEditing([depth], false); await pause(500)
                let there = await pedal(depth), speed = await pedal(rate)
                check("rate \(speed.1), depth to \(target): pedal \(there.0) \"\(there.1)\", window \(controls[depth]?.normalized ?? -1) \"\(controls[depth]?.shown ?? "")\"", abs(there.0 - target) < 0.01 && controls[depth]?.text == there.1)
            }
        }
        set([rate], 0); await pause(500); let last = await pedal(depth).1; check("rate off again: window reads \"\(controls[depth]?.shown ?? "")\"", controls[depth]?.text == last)
        set([rate], before[0]); await pause(300); set([depth], before[1]); await pause(500)
        let a = await pedal(rate), b = await pedal(depth)
        check("restored: rate \(a.1), depth \(b.1)", abs(a.0 - before[0]) < 1e-4 && abs(b.0 - before[1]) < 1e-4); check("no warnings", notices.count == shown0)
    }

    /// For the demo checks, which have no pedal to write a value's text.
    func pretend(_ key: String, reads text: String) { controls[key]?.text = text }

    /// Moves the delay's pans and times, linked and apart, and puts them back. It touches nothing else.
    func panTest(_ check: (String, Bool) -> Void) async {
        let keys = [Self.panA, Self.panB, Self.panLink], before = keys.map { controls[$0]?.normalized ?? 0 }, shown0 = notices.count
        func drag(_ key: String, to target: Double) async {
            let from = controls[key]?.normalized ?? 0
            setEditing([key], true)
            for i in 1...40 { set([key], from + (target - from) * Double(i) / 40); try? await Task.sleep(for: .milliseconds(8)) }
            setEditing([key], false); try? await Task.sleep(for: .milliseconds(600))
        }
        /// Both on the pedal and in the window.
        func at(_ a: Double, _ b: Double) async -> Bool {
            for (key, want) in [(Self.panA, a), (Self.panB, b)] {
                guard let c = client, let mine = controls[key], let p = try? await c.node(.engine, mine.path).properties, let there = p["normalized_value"] as? Double else { return false }
                if abs(there - want) > 0.002 || abs(mine.normalized - want) > 0.002 || mine.text != p["string_value"] as? String { return false }
            }
            return true
        }
        set([Self.panLink], 1); try? await Task.sleep(for: .milliseconds(400))
        for (key, target) in [(Self.panB, 0.25), (Self.panA, 0.1), (Self.panB, 0.6)] {
            await drag(key, to: target); let a = key == Self.panA ? target : 1 - target
            check("linked: \(key.suffix(5)) moves both, mirrored", await at(a, 1 - a))
        }
        set([Self.panLink], 0); try? await Task.sleep(for: .milliseconds(400))
        await drag(Self.panB, to: 0.9); check("apart: pan B moves alone", await at(0.4, 0.9))
        await drag(Self.panA, to: 0.2); check("apart: pan A moves alone", await at(0.2, 0.9))
        set([Self.panLink], 1); try? await Task.sleep(for: .milliseconds(600))
        let a = controls[Self.panA]?.normalized ?? -1, b = controls[Self.panB]?.normalized ?? -1
        check("linking again: the window shows what the pedal did (A \(a), B \(b))", await at(a, b))
        set([Self.panLink], 0); try? await Task.sleep(for: .milliseconds(300))
        for (k, v) in zip(keys, before) { set([k], v); try? await Task.sleep(for: .milliseconds(300)) }
        var same = await at(before[0], before[1])
        if let c = client, let p = controls[Self.panLink]?.path { let link = try? await c.node(.engine, p).properties["normalized_value"] as? Double; same = same && link == before[2] }
        check("pans restored", same)
        let timeKeys = [Self.timeA, Self.timeB, Self.timeLink], times0 = timeKeys.map { controls[$0]?.normalized ?? 0 }
        func matches() async -> Bool { // window and pedal agree on both times
            for key in [Self.timeA, Self.timeB] {
                guard let c = client, let mine = controls[key], let p = try? await c.node(.engine, mine.path).properties, let there = p["normalized_value"] as? Double, abs(there - mine.normalized) < 1e-4, mine.text == p["string_value"] as? String else { return false }
            }
            return true
        }
        func times() -> String { "A \(controls[Self.timeA]?.shown ?? "?"), B \(controls[Self.timeB]?.shown ?? "?")" }
        set([Self.timeLink], 1); try? await Task.sleep(for: .milliseconds(400))
        await drag(Self.timeB, to: 0.3); check("times linked: B to 0.30 (\(times()))", await matches() && abs((controls[Self.timeB]?.normalized ?? -1) - 0.3) < 0.01)
        await drag(Self.timeA, to: 0.5); check("times linked: A to 0.50 (\(times()))", await matches() && abs((controls[Self.timeA]?.normalized ?? -1) - 0.5) < 0.01)
        set([Self.timeLink], 0); try? await Task.sleep(for: .milliseconds(400))
        await drag(Self.timeB, to: 0.2); check("times apart: only B moves (\(times()))", await matches() && abs((controls[Self.timeA]?.normalized ?? -1) - 0.5) < 0.01)
        set([Self.timeLink], 1); try? await Task.sleep(for: .milliseconds(600)); check("linking times again (\(times()))", await matches())
        await drag(Self.timeA, to: 0.4); check("times linked, not equal: A to 0.40 (\(times()))", await matches() && abs((controls[Self.timeB]?.normalized ?? -1) - 0.16) < 0.01)
        await drag(Self.timeB, to: 0.25); check("times linked, not equal: B to 0.25 (\(times()))", await matches() && abs((controls[Self.timeB]?.normalized ?? -1) - 0.25) < 0.01)
        set([Self.timeLink], 0); try? await Task.sleep(for: .milliseconds(300))
        for (k, v) in zip(timeKeys, times0) { set([k], v); try? await Task.sleep(for: .milliseconds(300)) }
        var back = true
        for (key, v) in zip(timeKeys, times0) { if let c = client, let path = controls[key]?.path { let now = try? await c.node(.engine, path).properties["normalized_value"] as? Double; if abs((now ?? -1) - v) > 1e-4 { back = false } } }
        check("times restored (\(times()))", back); check("no warnings", notices.count == shown0)
    }

    /// Assigns other presets to every position and every footswitch rig, then puts them back.
    private func assignTest(_ check: (String, Bool) -> Void) async {
        func stored() async -> [String] {
            var a: [String] = []
            for i in 1...6 { a.append((try? await client?.get(.panel, "\(Self.panel)/rig_uid_\(i)/value") as? String) ?? "?") }
            for k in ["A", "B", "C", "D"] { a.append(String((try? await client?.get(.panel, "\(Self.panel)/rig_\(k)_index/value") as? Int) ?? -1)) }
            return a
        }
        func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        let knob0 = rigKnob, slots0 = rigSlots, was = await stored(), here = rigPosition, bypass0 = bypassed
        guard knob0.count == 6, !knob0.contains(where: { $0.id.isEmpty }), slots0.count == 4 else { return check("six rigs to test with", false) }
        for i in 0..<6 { await assign(knob0[(i + 1) % 6], to: i) }
        check("six positions assigned", await stored().prefix(6).elementsEqual((0..<6).map { knob0[($0 + 1) % 6].id }) && rigKnob == (0..<6).map { knob0[($0 + 1) % 6] })
        check("the position in use is loaded at once", currentPreset == knob0[(here + 1) % 6].id)
        check("still in bypass and silent", bypassed == bypass0 && (!bypass0 || controls["MASTER/out/mute"]?.isOn == true))
        await assign(knob0[0], to: 1); check("one preset on two positions", rigKnob[1] == rigKnob[5] && banks[0].presets.count == 6)
        for i in 0..<4 { setRigSlot(i, (slots0[i] + 1) % 6) }; await pause(500)
        check("rigs A to D assigned", await stored().suffix(4).elementsEqual(slots0.map { String(($0 + 1) % 6) }))
        await assign(Preset(uid: String(repeating: "0", count: 32), rawName: "Nothing"), to: 0)
        check("a preset that doesn't exist is refused", notice != nil && rigKnob[0] == knob0[1]); notice = nil
        // The pedal announces changes to every client but the one that wrote, so the announcement is played here.
        if let c = client { _ = try? await c.set(.panel, Self.panel + "/rig_uid_1", knob0[0].id) }
        changed(Service.panel.rawValue, Self.panel + "/rig_uid_1")
        let start = Date(); while rigKnob[0] != knob0[0], Date().timeIntervalSince(start) < 4 { await pause(20) }
        let took = Date().timeIntervalSince(start); await pause(500)
        check("changes made elsewhere show up (\(String(format: "%.2f", took)) s)", took < 4 && rigKnob[0] == knob0[0])
        // Rigs A to D first: the pedal only looks at them again when a position changes.
        for i in 0..<4 { setRigSlot(i, slots0[i]) }; await pause(500); for i in 0..<6 { await assign(knob0[i], to: i) }
        check("assignments restored", await stored() == was && rigKnob == knob0 && rigSlots == slots0)
    }

    /// Exports a sound with a bit of everything, loads another preset and imports the file over it: the pedal must have the same as before. In bypass.
    private func fileTest(_ check: (String, Bool) -> Void) async {
        func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func pedal() async -> [String: Double] { var all: [String: Double] = [:]; for (k, v) in controls where k != "MASTER/out/mute" { if let c = client, let p = try? await c.node(.engine, v.path).properties["normalized_value"] as? Double { all[k] = p } }; return all }
        let p = "MASTER/effect_2/", active = currentPreset
        setBypass(true); set([Self.timeLink], 0); await pause(300)
        choose([p + "mode"], 3); await pause(300)
        set([Self.timeA], 0.16); set([Self.timeB], 0.4); set([p + "recirc"], 0.7); setCab((cab + 5) % 22); setMic(0, (mics[0] + 1) % 7); set(["AUX 2/effect_1/mf_gain"], 0.7); setMute(["AUX 3", "AUX 4"], true); await pause(300)
        set([Self.timeLink], 1); await pause(600)
        let was = await pedal(), names = [cab] + mics
        guard let file = await exportPreset(), let other = banks.flatMap(\.presets).first(where: { !$0.isUser && $0.id != active }) else { return check("exporting (\(notice ?? "-"))", false) }
        check("the file has no identifiers", !file.text.contains(device) && !file.text.contains(active))
        load(other); await pause(2500); let between = await pedal(); check("another sound", between != was)
        let start = Date(); await importPreset(file.text); let took = Date().timeIntervalSince(start)
        await pause(600)
        let now = await pedal(), wrong = was.filter { abs((now[$0.key] ?? -1) - $0.value) > 1e-4 }.keys.sorted()
        check("imported in \(String(format: "%.1f", took)) s: the same \(was.count) values \(wrong.prefix(5))", wrong.isEmpty && was.count > 300 && [cab] + mics == names)
        check("as changes that aren't saved, still in bypass", edited && !imported.isEmpty && currentPreset == other.id && bypassed && controls["MASTER/out/mute"]?.isOn == true)
        check("the window shows it", now.allSatisfy { abs((controls[$0.key]?.normalized ?? -1) - $0.value) < 1e-4 })
        // A new preset: the neutral sound, with the rest as it was.
        await newPreset(); await pause(600)
        let fresh = await pedal(), neutral = NewPreset.sound { controls[$0] != nil }
        let off = neutral.filter { k, v in controls[k].map { var c = $0; c.normalized = fresh[k] ?? -1; return !PresetFile.agrees(c, v) } ?? true }.keys.sorted()
        let moved = now.keys.filter { neutral[$0] == nil && abs((fresh[$0] ?? -1) - now[$0]!) > 1e-4 }.sorted()
        check("new preset: \(neutral.count) neutral values \(off.prefix(5)), the rest untouched \(moved.prefix(5))", off.isEmpty && moved.isEmpty && neutral.count == NewPreset.sound().count && [cab] + mics == names)
        var reads: [String] = []
        for k in ["AUX 1/out/gain", "MASTER/out/gain", "MASTER/effect_0/mf_gain", "MASTER/effect_1/meter", "MASTER/effect_2/power", "MASTER/effect_3/power", "MASTER/effect_3/bass"] { if let c = client, let path = controls[k]?.path { reads.append(((try? await c.node(.engine, path).properties["string_value"] as? String) ?? "?").trimmingCharacters(in: .whitespaces)) } }
        check("it reads \(reads)", reads.prefix(3).allSatisfy { amount($0) == 0 } && reads.dropFirst(3).prefix(3).allSatisfy { $0.lowercased() == "off" } && amount(reads.last) == 0)
        check("not saved, still in bypass", edited && isNew && userPreset == nil && activePreset == nil && currentPreset == other.id && bypassed && controls["MASTER/out/mute"]?.isOn == true)
    }

    /// The pedal's own mutes of both microphones and the room, such as "1011".
    private func pedalMutes() async -> String {
        var text = ""
        for key in Self.muteKeys {
            guard let c = client, let path = controls[key]?.path, let v = try? await c.node(.engine, path).properties["normalized_value"] as? Double else { return "?" }
            text += v == 1 ? "1" : "0"
        }
        return text
    }

    /// Saves, replaces, renames and deletes a preset of its own; every other preset must stay as it was.
    private func saveTest(_ check: (String, Bool) -> Void) async {
        func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func mine(_ t: String) -> Preset? { banks.first { $0.id == Bank.user }?.presets.first { $0.title == t } }
        let keep = ProcessInfo.processInfo.environment["OX_KEEP"] != nil
        let others = Set(banks.flatMap(\.presets)), mix = "MASTER/effect_3/mix", first = "Self Test Ñ 1", second = "Self Test 2"
        guard mine(first) == nil, mine(second) == nil else { return check("no preset left from an earlier test", false) }
        let mutes0 = await pedalMutes()
        setSolo(["AUX 2"], true); await pause(500)
        await saveAs("  " + first + " ")
        guard let p = mine(first) else { return check("save as new (\(notice ?? "-"))", false) }
        check("save as new", currentPreset == p.id && currentPresetName == first && userPreset == p)
        check("still in bypass", bypassed); await pause(1800)
        var now = await pedalMutes(); check("the solo goes on after saving, and is not an edit", now == "1011" && solo == ["AUX 2"] && !edited)
        check("saved means not edited; bypass kept", !edited && bypassed)
        await saveAs(first.lowercased()); check("a taken name is refused", mine(first.lowercased()) == nil && notice != nil); notice = nil
        let level = (controls[mix]?.normalized ?? 0) < 0.5 ? 0.75 : 0.25
        set([mix], level); setCab((cab + 1) % 22); await pause(700)
        let newCab = cab; check("changes are noticed", edited)
        await replace(p)
        check("replace, and the name follows the cabinet", !edited && notice == nil && mine(first)?.rawName.contains("_cab\(newCab)_") == true)
        await rename(p, to: second); check("rename", mine(second)?.id == p.id && mine(first) == nil && currentPresetName == second)
        if let other = others.first(where: { !$0.isUser }) { load(other); await pause(2500); check("loading ends the solo", solo.isEmpty); check("another preset is active, not edited", currentPreset == other.id && !edited) }
        setBypass(false); await pause(500)
        if let q = mine(second) { load(q); await pause(900) }
        now = await pedalMutes(); check("the solo was not saved", now == mutes0)
        check("saved sound comes back, not silent", currentPreset == p.id && abs((controls[mix]?.normalized ?? -1) - level) < 0.002 && cab == newCab && controls["MASTER/out/mute"]?.isOn == false)
        setBypass(true); await pause(400)
        if let q = others.first(where: { !$0.isUser }) { await delete(q); check("a factory preset can't be deleted", notice != nil); notice = nil }
        if !keep { await delete(p); check("delete", mine(second) == nil && notice == nil) }
        check("all other presets untouched", others.isSubset(of: Set(banks.flatMap(\.presets))))
    }
}
