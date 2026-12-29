import AppKit
import SwiftUI

/// Values typed by the user: what each control reads along its travel, and the position that reads what was typed.
/// Measured on the pedal, 77 positions of each control. The same as in `desktop/src/app/typed.ts`: change both.
enum Typed {
    /// `at` always grows. A number without a unit is in the first one. `words` are positions that read as text.
    private struct Scale {
        enum Kind { case plain, freq, time, pan, below }
        var at: (Double) -> Double, units: [String: Double] = [:], words: [String: Double] = [:], kind = Kind.plain, most = 0.0
    }

    private static func line(_ a: Double, _ b: Double) -> (Double) -> Double { { a + (b - a) * $0 } }
    private static func power(_ a: Double, _ b: Double) -> (Double) -> Double { { a * pow(b / a, $0) } }
    /// A taper through three readings: at the start, at the middle and at the end.
    private static func taper(_ a: Double, _ middle: Double, _ b: Double) -> (Double) -> Double {
        let m = middle - a, n = b - a, c = (n - m) / (n - 2 * m)
        return { a + n * (c - 1) * $0 / (c - $0) }
    }
    private static func mirrored(_ f: @escaping (Double) -> Double) -> (Double) -> Double { { $0 == 0.5 ? 0 : ($0 < 0.5 ? -1 : 1) * f(abs(2 * $0 - 1)) } }
    private static let volume: [(x: Double, y: Double)] = [(0, -144), (0.05, -86.1), (0.1518, -56), (0.3067, -32), (0.4713, -18), (0.5636, -12), (1, 12)]
    private static func fader(_ x: Double) -> Double {
        let i = max(1, volume.firstIndex { x <= $0.x } ?? volume.count - 1), a = volume[i - 1], b = volume[i]
        return a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x)
    }

    private static let scales: [String: Scale] = {
        let dB = ["db": 1.0], percent = ["%": 1.0], hertz = ["hz": 1.0], time = ["ms": 1.0, "s": 1000, "sec": 1000], silent = ["-inf": 0.0, "off": 0], wet = taper(0, 15, 100)
        func freq(_ at: @escaping (Double) -> Double, _ words: [String: Double] = [:]) -> Scale { .init(at: at, units: ["hz": 1, "k": 1000, "khz": 1000], words: words, kind: .freq) }
        let pan = Scale(at: line(-100, 100), words: ["c": 0.5, "center": 0.5, "centre": 0.5, "<0>": 0.5], kind: .pan)
        let level = Scale(at: { $0 < 0.25 ? -60 + 97.16 * $0 : -48 + 48 * $0 }, units: dB, words: silent, kind: .below), dial = Scale(at: line(1, 7))
        let delay = Scale(at: { max(0.14, 3000 * $0) }, units: time, kind: .time, most: 3), tone = Scale(at: line(-12, 12), units: dB)
        var s: [String: Scale] = [
            "gain": .init(at: fader, units: dB, words: silent), "pan": pan, "room_balance": pan, "balance": pan, "pan_a": pan, "pan_b": pan,
            "thermal": .init(at: line(0, 1)), "cone_cry_master_sensitivity": .init(at: line(-40, 16.56), units: dB, words: silent),
            "lc_freq": freq(power(20, 5000)), "hc_freq": freq(power(20, 20000)),
            "input": level, "output": level, "attack": dial, "release": dial,
            "delay_a": delay, "delay_b": delay, "level": .init(at: taper(-25, 0, 15), units: dB), "effect_2/mix": .init(at: mirrored(wet), units: percent),
            "recirc": .init(at: mirrored { 99000 * pow($0, 4) + 1 }, units: time, words: ["inf": 1, "-inf": 0], kind: .time, most: 99),
            "hi_pass": freq(power(18.87, 22000), ["off": 0]), "lo_pass": freq(power(20, 23332), ["off": 1]),
            "rate": .init(at: { $0 <= 0.25 ? 0.8 * $0 : $0 <= 0.75 ? 0.2 * pow(15, 2 * $0 - 0.5) : 3 * pow(10, 4 * $0 - 3) }, units: hertz, words: ["off": 0]),
            "depth": .init(at: line(0, 100), units: percent)]
        // The short modes have their own times, and their feedback is a percentage. The other controls read the same in every mode.
        for id in ["delay_a", "delay_b"] {
            s[id + "@CHORUS"] = .init(at: { max(0.14, 125 * $0) }, units: time, kind: .time, most: 3)
            s[id + "@FLANGER"] = .init(at: power(0.1423, 45), units: time, kind: .time, most: 3)
        }
        for mode in ["@CHORUS", "@FLANGER"] { s["recirc" + mode] = .init(at: line(-100, 100), units: percent) }
        s["pre_delay"] = .init(at: taper(0, 50, 250), units: time)
        s["effect_3/mix"] = .init(at: wet, units: percent)
        s["bass"] = tone; s["treble"] = tone
        s["width"] = .init(at: line(0, 100), units: percent)
        s["mod_rate"] = .init(at: taper(0.01, 0.1, 1), units: hertz)
        s["mod_depth"] = .init(at: line(0, 10), units: ["c": 1, "cents": 1])
        for b in EQBand.allCases {
            s[b.rawValue + "_freq"] = freq(b.freq)
            s[b.rawValue + "_gain"] = .init(at: EQBand.gain, units: dB)
            s[b.rawValue + "_q"] = b == .lf || b == .hf ? .init(at: line(0, 100), units: percent) : .init(at: EQBand.q)
        }
        return s
    }()
    private static func scale(_ key: String) -> Scale? {
        let parts = key.split(separator: "/").suffix(2).map(String.init)
        return scales[parts.joined(separator: "/")] ?? parts.last.flatMap { scales[$0] }
    }

    /// The key to pass below: the delay's times and feedback carry its mode in the short ones, such as "MASTER/effect_2/delay_a@CHORUS".
    static func key(_ key: String, _ controls: [String: Control]) -> String {
        let p = "MASTER/effect_2/"
        guard [p + "delay_a", p + "delay_b", p + "recirc"].contains(key), let c = controls[p + "mode"], c.options.indices.contains(c.index), ["CHORUS", "FLANGER"].contains(c.options[c.index]) else { return key }
        return key + "@" + c.options[c.index]
    }

    /// What the pedal reads at a position, in the first unit. For the checks.
    static func reading(_ key: String, _ x: Double) -> Double? { scale(key)?.at(x) }

    /// "-6.5db" -> (-6.5, "db"). Only plain numbers: no exponents, "nan" or "inf".
    private static func split(_ t: String) -> (value: Double, unit: String)? {
        let number = t.prefix { "-.0123456789".contains($0) }
        guard number.contains(where: { "0123456789".contains($0) }), number.lastIndex(of: "-").map({ $0 == number.startIndex }) ?? true, let v = Double(number.hasSuffix(".") ? number + "0" : number) else { return nil }
        return (v, String(t.dropFirst(number.count)))
    }

    /// The position for what the user typed, at the nearest end if it's out of range; nil if it isn't a value for this control.
    static func position(_ key: String, shows: String, options: [String] = [], _ text: String) -> Double? {
        var t = text.lowercased().filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
        for (a, b) in [("−", "-"), ("–", "-"), ("∞", "inf")] { t = t.replacingOccurrences(of: a, with: b) }
        if t.hasPrefix("+") { t.removeFirst() }
        if options.count > 1 { // steps, such as the reverb's decay in seconds: the nearest, and the middle one if several read the same
            guard let (n, unit) = split(t), n >= 0, !t.hasPrefix("-"), ["", "s", "sec", "ms"].contains(unit) else { return nil }
            let steps = options.map { split($0.lowercased().filter { !$0.isWhitespace })?.value }
            guard !steps.contains(nil) else { return nil }
            let off = steps.map { abs($0! - n * (unit == "ms" ? 0.001 : 1)) }, least = off.min()!, best = off.indices.filter { off[$0] < least + 1e-6 }
            return Double(best[best.count / 2]) / Double(options.count - 1)
        }
        guard let scale = scale(key) else { return nil }
        if let x = scale.words[t] { return x }
        if shows.contains("/") { return nil } // synced to the tempo, it goes by notes, such as 1/8
        var v: Double
        if scale.kind == .pan {
            var side: Character?
            if let c = t.first, "lr".contains(c) { side = c; t.removeFirst() } else if let c = t.last, "lr".contains(c) { side = c; t.removeLast() }
            guard let (n, unit) = split(t), unit.isEmpty else { return nil }
            v = side.map { abs(n) * ($0 == "l" ? -1 : 1) } ?? n
        } else {
            guard let (n, unit) = split(t), unit.isEmpty || scale.units[unit] != nil else { return nil }
            v = n * (scale.units[unit] ?? 1)
            if unit.isEmpty {
                if scale.kind == .freq, v > 0, v < 20 { v *= 1000 } // "3.5" can only be 3.5 k
                if scale.kind == .time, !shows.hasSuffix("ms"), abs(v) <= scale.most { v *= 1000 } // in seconds, if that's what it shows
            }
            if scale.kind == .below, v > 0 { v = -v } // it only goes up to 0: "24" isn't the maximum
        }
        if scale.at(0) >= v { return 0 }
        var low = 0.0, high = 1.0
        if scale.words["inf"] != nil { low = 0.002; high = 0.998 } // endless repeats have to be asked for by name
        else if scale.at(1) <= v { return 1 }
        for _ in 0..<50 {
            let middle = (low + high) / 2, at = scale.at(middle)
            if at == v { return middle }
            if at < v { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }

    /// The formulas and the typed values against what a real pedal read. Returns what is wrong.
    static func check(_ file: String) -> (count: Int, wrong: [String]) {
        guard let data = FileManager.default.contents(atPath: file), let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let points = all["points"] as? [String: [[Any]]], let typed = all["typed"] as? [[Any]] else { return (0, ["can't read \(file)"]) }
        var count = 0, wrong: [String] = []
        func expect(_ ok: Bool, _ what: @autoclosure () -> String) { count += 1; if !ok { wrong.append(what()) } }
        for (key, list) in points where !key.hasSuffix("reverb_time") {
            for p in list {
                guard let x = p[0] as? Double, let text = p[1] as? String, let (n, _) = split(text.filter { !$0.isWhitespace }) else { continue } // OFF, INF
                let thousands = text.hasSuffix("k") || (text.hasSuffix("s") && !text.hasSuffix("ms")), sides = key.hasPrefix("AUX") && (key.hasSuffix("/pan") || key.hasSuffix("balance"))
                let unit = thousands ? 1000.0 : sides ? 100 : 1, value = n * unit * (text.hasSuffix("L") ? -1 : 1)
                let digits = text.split(separator: " ")[0].split(separator: ".").dropFirst().first?.filter(\.isNumber).count ?? 0, near = max(pow(10, -Double(digits)), 1e-3) * unit * 0.76
                expect(abs((reading(key, x) ?? .infinity) - value) <= near, "\(key) at \(x) reads \(text), not \(reading(key, x) ?? .nan)")
                let back = position(key, shows: text, sides ? String(value) : text)
                expect(back.map { abs(reading(key, $0)! - value) <= near } ?? false, "\(key): \(text) typed gives \(back ?? .nan)")
            }
        }
        for t in typed {
            guard let key = t[0] as? String, let shows = t[1] as? String, let text = t[2] as? String else { continue }
            let x = position(key, shows: shows, text), wanted = t[3] as? Double
            expect(wanted.map { w in x.map { $0 >= 0 && $0 <= 1 && abs(reading(key, $0)! - w) <= abs(w) * 1e-6 + 1e-6 } ?? false } ?? (x == nil), "\(key), “\(text)” typed: \(x ?? .nan)")
        }
        let ends = ["inf", "-INF", "120 s", "0"].map { position("MASTER/effect_2/recirc", shows: "1.8 s", $0) ?? -1 }
        expect(ends[0] == 1 && ends[1] == 0 && ends[2] < 1 && ends[3] == 0.5, "endless repeats only by name: \(ends)")
        let decay = ["0.8", "0.95 s", "9", "850 ms", "-1", "abc"].map { position("MASTER/effect_3/reverb_time", shows: "2.0 s", options: ["0.5 s", "0.8 s", "0.8 s", "0.8 s", "1.0 s"], $0) }
        expect(decay == [0.5, 1, 1, 0.5, nil, nil], "the nearest step: \(decay)")
        return (count, wrong)
    }
}

/// The field that is open under a control. Only a class because `@State` needs Xcode.
@MainActor final class Typing: ObservableObject {
    @Published var open = false
    @Published var wrong = false
    @Published var text = "" { didSet { if text != oldValue { wrong = false } } }
    private var monitor: Any?

    /// Clicks on knobs and buttons don't take the focus away, so they are watched for.
    func start(_ now: String, leave: @escaping () -> Void) {
        text = now; wrong = false; open = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { e in
            let hit = e.window?.contentView.flatMap { $0.hitTest($0.superview?.convert(e.locationInWindow, from: nil) ?? e.locationInWindow) }
            if !(hit is NSTextView || hit is NSTextField) { MainActor.assumeIsolated(leave) }
            return e
        }
    }
    func close() {
        open = false
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
    }
}

/// What a control reads. A click lets the user type another value: Return sets it and Escape leaves it as it was.
struct Reading: View {
    @ObservedObject var model: OxModel
    let name: String, keys: [String], text: String, font: Font, ink: Color
    var k: CGFloat = 1, idle = false
    @ObservedObject var typing: Typing
    @FocusState private var focused: Bool

    var body: some View {
        if idle { label } else {
            Button { typing.start(text) { accept(leaving: true) } } label: { label.contentShape(Rectangle()) }.buttonStyle(.plain).help("Click to type a value")
                .overlay {
                    if typing.open {
                        TextField("", text: $typing.text).textFieldStyle(.plain).font(font).foregroundStyle(Theme.cream).multilineTextAlignment(.center).focused($focused)
                            .padding(.vertical, 2 * k).frame(width: 66 * k)
                            .background(RoundedRectangle(cornerRadius: 4 * k).fill(Color(red: 0.08, green: 0.067, blue: 0.06)))
                            .overlay(RoundedRectangle(cornerRadius: 4 * k).strokeBorder(typing.wrong ? Color.red : Theme.amber, lineWidth: typing.wrong ? 1.5 : 1))
                            .accessibilityLabel("Type " + name)
                            .onSubmit { accept(leaving: false) }.onExitCommand { typing.close() }
                            .onAppear { focused = true }.onDisappear { typing.close() }
                            .onChange(of: focused) { _, now in if !now, !typing.wrong { accept(leaving: true) } }
                    }
                }
                .zIndex(typing.open ? 1 : 0)
        }
    }
    private var label: some View { Text(text).font(font).foregroundStyle(ink).lineLimit(1).fixedSize() }

    /// Something that isn't a value stays there to be corrected, unless the user has gone elsewhere.
    private func accept(leaving: Bool) {
        guard typing.open else { return }
        let now = typing.text.trimmingCharacters(in: .whitespaces)
        if now == text { return typing.close() }
        if let c = model.controls[keys[0]], let x = Typed.position(Typed.key(keys[0], model.controls), shows: c.shown, options: c.options, now) { typing.close(); model.set(keys, x) }
        else if leaving { typing.close() }
        else { typing.wrong = true; focused = true }
    }
}

extension Double { func rounded(to n: Double) -> Double { (self * n).rounded() / n } }
