import SwiftUI

/// A wooden rack holding one unit. Like the console, it is laid out at one size and scaled as a whole.
struct Rack<Unit: View>: View {
    let unitHeight: CGFloat
    @ViewBuilder let unit: (CGFloat) -> Unit
    static var full: CGSize { CGSize(width: 828, height: 368) }

    var body: some View {
        GeometryReader { g in
            let k = min(g.size.width / Self.full.width, g.size.height / Self.full.height), side = 16 * k
            HStack(spacing: 0) {
                WoodSide(radius: 5 * k).frame(width: side)
                VStack(spacing: 2 * k) {
                    Vent(k: k, turn: 35)
                    unit(k).frame(height: unitHeight * k)
                    Vent(k: k, turn: 70)
                }
                .padding(.vertical, 7 * k)
                .background { Rails(k: k) }
                WoodSide(left: false, radius: 5 * k, flip: true).frame(width: side)
            }
            .frame(width: Self.full.width * k, height: Self.full.height * k)
            .background { RoundedRectangle(cornerRadius: 5 * k).fill(.black).shadow(color: .black.opacity(0.6), radius: 8, y: 4) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The dark inside of the rack, with the drilled rails the units are screwed to.
private struct Rails: View {
    let k: CGFloat
    var body: some View {
        Canvas { ctx, s in
            ctx.fill(Path(CGRect(origin: .zero, size: s)), with: .color(Color(white: 0.03)))
            for x in [0, s.width - 26 * k] {
                ctx.fill(Path(CGRect(x: x, y: 0, width: 26 * k, height: s.height)), with: .linearGradient(Gradient(colors: [Color(white: 0.2), Color(white: 0.12)]), startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x + 26 * k, y: 0)))
                for y in stride(from: 3 * k, to: s.height, by: 12 * k) { ctx.fill(Path(CGRect(x: x + 10 * k, y: y, width: 6 * k, height: 6 * k)), with: .color(.black)) }
            }
        }
    }
}

/// A slotted blank panel, which takes the room the unit leaves.
private struct Vent: View {
    let k: CGFloat, turn: Double
    var body: some View {
        Canvas { ctx, s in
            let wide = 11 * k, step = 17 * k, from = 46 * k, n = Int((s.width - 2 * from) / step), tall = s.height - 12 * k
            guard tall > 4 * k else { return }
            for i in 0...max(n, 0) {
                let slot = Path(roundedRect: CGRect(x: from + CGFloat(i) * step, y: 6 * k, width: wide * 0.5, height: tall), cornerRadius: wide / 4)
                ctx.fill(slot.offsetBy(dx: 0, dy: 1), with: .color(.white.opacity(0.13))); ctx.fill(slot, with: .color(.black.opacity(0.9)))
            }
        }
        .modifier(Plate(k: k, colors: [Color(white: 0.17), Color(white: 0.11)], turn: turn, screws: 1)).accessibilityHidden(true)
    }
}

/// A metal front panel with its ears and screws.
private struct Plate: ViewModifier {
    let k: CGFloat, colors: [Color], turn: Double
    var screws = 2 // on each ear
    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 2 * k).fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
                    .overlay { Materials.brushedAcross.resizable().opacity(0.55).clipShape(RoundedRectangle(cornerRadius: 2 * k)) }
                    .overlay(RoundedRectangle(cornerRadius: 2 * k).strokeBorder(LinearGradient(colors: [.white.opacity(0.38), .white.opacity(0.04), .black.opacity(0.5)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .shadow(color: .black.opacity(0.7), radius: 2, y: 2)
            }
            .overlay { HStack { ear(turn); Spacer(); ear(turn + 110) }.padding(.horizontal, 5 * k).allowsHitTesting(false) }
    }
    private func ear(_ a: Double) -> some View {
        VStack {
            Screw(size: 11 * k, turn: a)
            if screws > 1 { Spacer(); Screw(size: 11 * k, turn: a * 1.7 + 25) }
        }.padding(.vertical, screws > 1 ? 13 * k : 0)
    }
}

/// Silk-screened lettering.
private struct Print: View {
    let text: String, k: CGFloat, ink: Color
    var size: CGFloat = 9
    var body: some View { Text(text.uppercased()).font(.system(size: size * k, weight: .bold, design: .rounded)).tracking(size * 0.13 * k).foregroundStyle(ink).lineLimit(1).fixedSize() }
}

/// A small push button with a red light over it.
private struct RackButton: View {
    let k: CGFloat, label: String, on: Bool, ink: Color
    var name: String? = nil, width: CGFloat = 34, choice = false // one of several, or a switch
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 3.5 * k) {
                Lamp(on: on, size: 6.5 * k, color: Theme.red).padding(1 * k).background(Circle().fill(.black.opacity(0.7)))
                RoundedRectangle(cornerRadius: 2.5 * k).fill(LinearGradient(colors: on ? [Color(white: 0.10), Color(white: 0.17)] : [Color(white: 0.34), Color(white: 0.15)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 2.5 * k).strokeBorder(.black.opacity(0.8), lineWidth: 1))
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(on ? 0.05 : 0.28)).frame(height: 1).padding(.horizontal, 3 * k).padding(.top, 1.5 * k) }
                    .shadow(color: .black.opacity(on ? 0.2 : 0.55), radius: (on ? 0.5 : 1.5) * k, y: (on ? 0.5 : 2) * k)
                    .frame(width: width * k, height: 17 * k)
                Text(label).font(.system(size: 9 * k, weight: .bold, design: .rounded)).foregroundStyle(ink).lineLimit(1).fixedSize()
            }.padding(.horizontal, 3 * k).padding(.vertical, 2 * k).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(name ?? label).accessibilityValue(choice ? "" : on ? "On" : "Off").accessibilityAddTraits(choice ? (on ? .isSelected : []) : .isToggle)
    }
}

/// A group of buttons with one lit, bound to a control with a few positions.
private struct RackPick: View {
    @ObservedObject var model: OxModel
    let k: CGFloat, title: String, key: String, ink: Color
    var titles: [String]? = nil, first = 0, width: CGFloat = 34 // `first`: the position of the first button
    var body: some View {
        if let c = model.controls[key] {
            VStack(spacing: 4 * k) {
                Print(text: title, k: k, ink: ink)
                HStack(spacing: 2 * k) {
                    ForEach(Array((titles ?? c.options).enumerated()), id: \.offset) { n, t in
                        let i = first + n
                        RackButton(k: k, label: t, on: i == c.index, ink: ink, name: "\(title) \(c.options.indices.contains(i) ? c.options[i] : t)", width: width, choice: true) { model.choose([key], i) }
                    }
                }
            }
        }
    }
}

private struct RackSwitch: View {
    @ObservedObject var model: OxModel
    let k: CGFloat, label: String, key: String, ink: Color
    var name: String? = nil
    var body: some View { if let c = model.controls[key] { RackButton(k: k, label: label, on: c.isOn, ink: ink, name: name) { model.set([key], c.isOn ? 0 : 1) } } }
}

/// Knobs in a row, evenly spaced, in the unit's own style.
private struct RackKnobs: View {
    @ObservedObject var model: OxModel
    let prefix: String, items: [(label: String, id: String)], size: CGFloat, style: KnobStyle
    var zero: Set<String> = [] // controls whose zero is at the centre
    var ends: [String: (String, String)] = [:]
    var idle: [String: String] = [:]
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(items, id: \.id) { i in Knob(model: model, label: i.label, keys: [prefix + i.id], size: size * style.scale, catches: zero.contains(i.id), ends: ends[i.id], idle: idle[i.id], name: nil, style: style).frame(maxWidth: .infinity) }
        }
    }
}

// MARK: Compressor, after the black-faced FET limiters

struct CompPage: View {
    @ObservedObject var model: OxModel
    private let p = "MASTER/effect_1/", ink = Color(white: 0.93)
    var body: some View {
        Rack(unitHeight: 226) { k in
            HStack(spacing: 0) {
                RackKnobs(model: model, prefix: p, items: [("INPUT", "input"), ("OUTPUT", "output"), ("ATTACK", "attack"), ("RELEASE", "release")], size: 82, style: .init(ink: ink, metal: true, scale: k),
                          ends: ["input": ("OFF", "MAX"), "output": ("OFF", "MAX"), "attack": ("SLOW", "FAST"), "release": ("SLOW", "FAST")])
                    .frame(width: 452 * k)
                ratio(k).frame(width: 92 * k)
                VStack(spacing: 9 * k) {
                    Meter(k: k, title: "VU", marks: Self.vu, value: 0.70, lit: model.compressorOn, red: 0.70).frame(width: 168 * k, height: 112 * k)
                    HStack(alignment: .center, spacing: 14 * k) {
                        VStack(alignment: .leading, spacing: 2 * k) { Print(text: "1176", k: k, ink: ink, size: 15); Print(text: "Compressor", k: k, ink: ink.opacity(0.75), size: 8.5) }
                        Spacer(minLength: 0)
                        RackButton(k: k, label: "ON", on: model.compressorOn, ink: ink, name: "Compressor") { model.setCompressor(!model.compressorOn) }
                    }.frame(width: 160 * k)
                }.frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 32 * k)
            .modifier(Plate(k: k, colors: [Color(white: 0.15), Color(white: 0.085)], turn: 15))
        }
    }
    static let vu: [(Double, String)] = [(0.02, "20"), (0.2, "10"), (0.36, "7"), (0.45, "5"), (0.55, "3"), (0.70, "0"), (0.86, "2"), (0.98, "3")]

    /// A column of push buttons, as on the original.
    private func ratio(_ k: CGFloat) -> some View {
        VStack(spacing: 5 * k) {
            Print(text: "Ratio", k: k, ink: ink, size: 10)
            if let c = model.controls[p + "ratio"] {
                ForEach(Array(c.options.enumerated()).reversed(), id: \.offset) { i, t in
                    let on = i == c.index
                    Button { model.choose([p + "ratio"], i) } label: {
                        HStack(spacing: 6 * k) {
                            Text(t.replacingOccurrences(of: ":1", with: "")).font(.system(size: 11 * k, weight: .bold, design: .rounded)).foregroundStyle(on ? ink : ink.opacity(0.6)).frame(width: 24 * k, alignment: .trailing)
                            RoundedRectangle(cornerRadius: 2.5 * k).fill(LinearGradient(colors: on ? [Color(white: 0.05), Color(white: 0.13)] : [Color(white: 0.42), Color(white: 0.2)], startPoint: .top, endPoint: .bottom))
                                .overlay(RoundedRectangle(cornerRadius: 2.5 * k).strokeBorder(.black.opacity(0.85), lineWidth: 1))
                                .shadow(color: .black.opacity(on ? 0.1 : 0.7), radius: 1.5 * k, y: (on ? 0 : 2) * k).frame(width: 32 * k, height: 21 * k)
                            Lamp(on: on, size: 6.5 * k, color: Theme.red)
                        }.frame(height: 25 * k).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Ratio \(t)").accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}

/// A moving-coil meter. `value` runs from 0 to 1 along the scale; from `red` on, the scale is red.
private struct Meter: View {
    let k: CGFloat, title: String, marks: [(at: Double, text: String)], value: Double, lit: Bool
    var red = 2.0
    var body: some View {
        Canvas { ctx, s in
            let box = CGRect(origin: .zero, size: s), face = box.insetBy(dx: 7 * k, dy: 7 * k)
            ctx.fill(Path(roundedRect: box, cornerRadius: 5 * k), with: .linearGradient(Gradient(colors: [Color(white: 0.22), Color(white: 0.04)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: s.height)))
            ctx.stroke(Path(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 5 * k), with: .color(.black), lineWidth: 1)
            let light = lit ? [Color(red: 1, green: 0.93, blue: 0.72), Color(red: 0.95, green: 0.78, blue: 0.47)] : [Color(red: 0.56, green: 0.53, blue: 0.45), Color(red: 0.40, green: 0.375, blue: 0.31)]
            ctx.fill(Path(roundedRect: face, cornerRadius: 3 * k), with: .radialGradient(Gradient(colors: light), center: CGPoint(x: face.midX, y: face.minY + 8 * k), startRadius: 0, endRadius: face.width * 0.75))
            ctx.clip(to: Path(roundedRect: face, cornerRadius: 3 * k))
            let pivot = CGPoint(x: face.midX, y: face.maxY + face.height * 0.28), r = face.height * 0.93, ink = Color(white: 0.1), hot = Color(red: 0.72, green: 0.08, blue: 0.05)
            func at(_ v: Double, _ radius: CGFloat) -> CGPoint { let a = (-46 + 92 * v) * .pi / 180; return CGPoint(x: pivot.x + sin(a) * radius, y: pivot.y - cos(a) * radius) }
            func arc(_ from: Double, _ to: Double) -> Path { var p = Path(); for i in 0...24 { let q = at(from + (to - from) * Double(i) / 24, r); if i == 0 { p.move(to: q) } else { p.addLine(to: q) } }; return p }
            ctx.stroke(arc(0, min(red, 1)), with: .color(ink), lineWidth: 1.2 * k)
            if red < 1 { ctx.stroke(arc(red, 1), with: .color(hot), lineWidth: 3 * k) }
            for m in marks {
                let c = m.at >= red ? hot : ink
                var tick = Path(); tick.move(to: at(m.at, r)); tick.addLine(to: at(m.at, r + 5 * k)); ctx.stroke(tick, with: .color(c), lineWidth: 1.1 * k)
                ctx.draw(Text(m.text).font(.system(size: 8.5 * k, weight: .semibold)).foregroundColor(c), at: at(m.at, r + 11 * k))
            }
            ctx.draw(Text(title).font(.system(size: 9.5 * k, weight: .bold)).foregroundColor(ink), at: CGPoint(x: face.midX, y: face.maxY - 17 * k))
            var needle = Path(); needle.move(to: at(value, r * 0.3)); needle.addLine(to: at(value, r + 3 * k))
            ctx.stroke(needle.offsetBy(dx: 2 * k, dy: 2 * k), with: .color(.black.opacity(0.22)), lineWidth: 1.6 * k)
            ctx.stroke(needle, with: .color(.black), lineWidth: 1.3 * k)
            ctx.fill(Path(CGRect(x: face.minX, y: face.maxY - 7 * k, width: face.width, height: 7 * k)), with: .color(Color(white: 0.08)))
            ctx.fill(Path { p in p.move(to: face.origin); p.addLine(to: CGPoint(x: face.minX + face.width * 0.55, y: face.minY)); p.addLine(to: CGPoint(x: face.minX + face.width * 0.2, y: face.maxY)); p.addLine(to: CGPoint(x: face.minX, y: face.maxY)) }, with: .color(.white.opacity(0.09)))
        }.accessibilityHidden(true)
    }
}

// MARK: Delay, after the blue digital delays of the eighties

struct DelayPage: View {
    @ObservedObject var model: OxModel
    private let p = "MASTER/effect_2/", ink = Color(red: 0.93, green: 0.93, blue: 0.88), accent = Color(red: 0.98, green: 0.80, blue: 0.35)
    private func text(_ id: String) -> String { model.controls[p + id]?.shown ?? "" }
    var body: some View {
        Rack(unitHeight: 304) { k in
            let style = KnobStyle(ink: ink, scale: k), on = model.controls[p + "power"]?.isOn == true
            VStack(spacing: 0) {
                HStack(spacing: 12 * k) {
                    VStack(alignment: .leading, spacing: 2 * k) { Print(text: "Stereo", k: k, ink: accent, size: 9); Print(text: "Digital Delay", k: k, ink: ink, size: 12) }
                    HStack(spacing: 10 * k) { Digits(k: k, label: "A", text: text("delay_a"), on: on); Digits(k: k, label: "B", text: text("delay_b"), on: on) }.fixedSize()
                        .padding(.horizontal, 10 * k).frame(height: 48 * k).background { Glass(k: k) }
                    Echoes(k: k, a: milliseconds(text("delay_a")), b: milliseconds(text("delay_b")), feedback: text("recirc"), on: on)
                        .frame(maxWidth: .infinity).frame(height: 48 * k).background { Glass(k: k) }
                    HStack(spacing: 2 * k) {
                        RackSwitch(model: model, k: k, label: "TIME LINK", key: p + "link", ink: ink, name: "Link Time A and Time B")
                        // The tempo can't be set, so this is only offered to turn it off when a preset brings it on.
                        if model.controls[p + "sync"]?.isOn == true { RackSwitch(model: model, k: k, label: "SYNC", key: p + "sync", ink: ink, name: "Sync to tempo") }
                        RackSwitch(model: model, k: k, label: "ON", key: p + "power", ink: accent, name: "Delay")
                    }
                }
                Spacer(minLength: 0)
                rule(k)
                Spacer(minLength: 0)
                HStack(spacing: 10 * k) {
                    RackKnobs(model: model, prefix: p, items: [("TIME A", "delay_a"), ("TIME B", "delay_b"), ("FEEDBACK", "recirc"), ("MIX", "mix"), ("LEVEL", "level")], size: 46, style: style, zero: ["recirc", "mix", "level"])
                    RackPick(model: model, k: k, title: "Mode", key: p + "mode", ink: accent, titles: ["Dual", "Crossover", "Ping Pong", "Chorus", "Flanger"], width: 36).fixedSize()
                }
                Spacer(minLength: 0)
                rule(k)
                Spacer(minLength: 0)
                HStack(spacing: 10 * k) {
                    RackKnobs(model: model, prefix: p, items: [("LOW CUT", "hi_pass"), ("HIGH CUT", "lo_pass"), ("PAN A", "pan_a")], size: 34, style: style, zero: ["pan_a"])
                    RackSwitch(model: model, k: k, label: "PAN LINK", key: p + "pan_link", ink: ink, name: "Link Pan A and Pan B")
                    RackKnobs(model: model, prefix: p, items: [("PAN B", "pan_b"), ("MOD RATE", "rate"), ("MOD DEPTH", "depth")], size: 34, style: style, zero: ["pan_b"], idle: ["depth": "Rate off"])
                    // One control with six positions: two waves, each with three phases between the left and right sides.
                    HStack(spacing: 6 * k) {
                        RackPick(model: model, k: k, title: "LFO Sine", key: p + "lfo", ink: accent, titles: ["0°", "90°", "180°"], width: 30)
                        RackPick(model: model, k: k, title: "LFO Triangle", key: p + "lfo", ink: accent, titles: ["0°", "90°", "180°"], first: 3, width: 30)
                    }.fixedSize().opacity(text("rate").uppercased() == "OFF" ? 0.45 : 1) // like the depth, it does nothing then
                }
            }
            .padding(.horizontal, 36 * k).padding(.vertical, 11 * k)
            .modifier(Plate(k: k, colors: [Color(red: 0.135, green: 0.205, blue: 0.34), Color(red: 0.085, green: 0.135, blue: 0.24)], turn: 48))
        }
    }
    private func rule(_ k: CGFloat) -> some View { Rectangle().fill(accent.opacity(0.55)).frame(height: max(1, k)) }
}

/// A dark red display window.
private struct Glass: View {
    let k: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: 3 * k).fill(LinearGradient(colors: [Color(red: 0.12, green: 0.012, blue: 0.015), Color(red: 0.07, green: 0.006, blue: 0.01)], startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: 3 * k).strokeBorder(.black, lineWidth: 1.5 * k)).shadow(color: .white.opacity(0.2), radius: 0, y: 1)
    }
}
private let glow = Color(red: 1, green: 0.17, blue: 0.10)

/// A delay time in seven-segment digits, dimmed while the delay is off. Anything that isn't a number is written out.
private struct Digits: View {
    let k: CGFloat, label: String, text: String, on: Bool
    private static let segments: [Character: [Int]] = ["0": [0, 1, 2, 3, 4, 5], "1": [1, 2], "2": [0, 1, 6, 4, 3], "3": [0, 1, 6, 2, 3], "4": [5, 6, 1, 2], "5": [0, 5, 6, 2, 3], "6": [0, 5, 4, 3, 2, 6], "7": [0, 1, 2], "8": [0, 1, 2, 3, 4, 5, 6], "9": [0, 1, 2, 3, 5, 6], "-": [6]]
    var body: some View {
        let parts = text.split(separator: " ", maxSplits: 1).map(String.init), number = parts.first ?? "", plain = !number.isEmpty && number.allSatisfy { Self.segments[$0] != nil || $0 == "." }
        HStack(alignment: .bottom, spacing: 5 * k) {
            Text(label).font(.system(size: 9 * k, weight: .bold)).foregroundStyle(glow.opacity(on ? 0.8 : 0.4))
            if plain {
                let digits = number.filter { $0 != "." }.count
                Canvas { ctx, s in
                    var slot = max(4 - digits, 0) // right-aligned over unlit places
                    for i in 0..<4 { draw(ctx, "8", i, 0.07) }
                    for c in number {
                        if c == "." { ctx.fill(Path(ellipseIn: CGRect(x: CGFloat(slot) * 17 * k - 3.6 * k, y: 25 * k, width: 3 * k, height: 3 * k)), with: .color(glow.opacity(on ? 1 : 0.4))); continue }
                        if on { var soft = ctx; soft.addFilter(.blur(radius: 3 * k)); draw(soft, c, slot, 0.6) }
                        draw(ctx, c, slot, on ? 1 : 0.4); slot += 1
                    }
                }.frame(width: 68 * k, height: 28 * k)
                Text(parts.count > 1 ? parts[1] : "").font(.system(size: 9 * k, weight: .bold)).foregroundStyle(glow.opacity(on ? 0.8 : 0.4)).fixedSize().frame(width: 15 * k, alignment: .leading) // the same for "ms" and "s"
            } else {
                Text(text).font(.system(size: 17 * k, weight: .semibold, design: .monospaced)).foregroundStyle(glow.opacity(on ? 1 : 0.4)).lineLimit(1).minimumScaleFactor(0.5).frame(width: 88 * k)
            }
        }.accessibilityHidden(true)
    }
    private func draw(_ ctx: GraphicsContext, _ c: Character, _ slot: Int, _ strength: Double) {
        let x = CGFloat(slot) * 17, w: CGFloat = 11, h: CGFloat = 26, t: CGFloat = 2.6
        for s in Self.segments[c] ?? [] {
            let (a, b): (CGPoint, CGPoint) = [(CGPoint(x: 1.5, y: 0), CGPoint(x: w - 1.5, y: 0)), (CGPoint(x: w, y: 1.5), CGPoint(x: w, y: h / 2 - 1.5)), (CGPoint(x: w, y: h / 2 + 1.5), CGPoint(x: w, y: h - 1.5)), (CGPoint(x: 1.5, y: h), CGPoint(x: w - 1.5, y: h)),
                                              (CGPoint(x: 0, y: h / 2 + 1.5), CGPoint(x: 0, y: h - 1.5)), (CGPoint(x: 0, y: 1.5), CGPoint(x: 0, y: h / 2 - 1.5)), (CGPoint(x: 1.5, y: h / 2), CGPoint(x: w - 1.5, y: h / 2))][s]
            func place(_ p: CGPoint) -> CGPoint { CGPoint(x: (x + 3.5 + p.x - p.y * 0.08) * k, y: (p.y + 1) * k) } // slightly slanted
            var line = Path(); line.move(to: place(a)); line.addLine(to: place(b))
            ctx.stroke(line, with: .color(glow.opacity(strength)), style: .init(lineWidth: t * k, lineCap: .round))
        }
    }
}

/// The echoes of both sides fading over three seconds, from the delay time and feedback the pedal reports.
/// The feedback comes as the time to fade away, or in the short modes (chorus and flanger) as a percentage. Below zero it is inverted.
private struct Echoes: View {
    let k: CGFloat, a: Double, b: Double, feedback: String, on: Bool
    var body: some View {
        Canvas { ctx, s in
            let amount = abs(amount(feedback) ?? 0), percent = feedback.contains("%")
            func fade(_ n: Int, _ time: Double) -> Double { percent ? pow(min(amount / 100, 1), Double(n - 1)) : pow(10, -3 * Double(n - 1) * time / 1000 / max(amount, 0.05)) }
            let span = 3000.0, mid = s.height / 2, room = mid - 7 * k
            // Side A above, side B below, and how much time the whole width covers.
            func note(_ t: String, _ x: CGFloat, _ y: CGFloat) { ctx.draw(Text(t).font(.system(size: 8 * k, weight: .bold)).foregroundColor(glow.opacity(on ? 0.7 : 0.4)), at: CGPoint(x: x, y: y)) }
            note("A", 9 * k, mid - 10 * k); note("B", 9 * k, mid + 10 * k); note("3 s", s.width - 13 * k, mid)
            func bar(_ t: Double, _ level: Double, _ up: Bool, _ strength: Double) {
                let h = max(CGFloat(level) * room, 0.8 * k), x = 20 * k + CGFloat(t / span) * (s.width - 46 * k)
                ctx.fill(Path(CGRect(x: x - 1.3 * k, y: up ? mid - 1 * k - h : mid + 1 * k, width: 2.6 * k, height: h)), with: .color(glow.opacity(strength * (on ? 1 : 0.4))))
            }
            bar(0, 1, true, 1); bar(0, 1, false, 1)
            for (time, up) in [(a, true), (b, false)] where time > 5 {
                for n in 1...max(1, min(120, Int(span / time))) { let t = Double(n) * time; if t < span { bar(t, 0.9 * fade(n, time), up, 0.8) } }
            }
        }.accessibilityHidden(true)
    }
}

// MARK: Reverb, after the remote controls of the big studio plates

struct ReverbPage: View {
    @ObservedObject var model: OxModel
    private let p = "MASTER/effect_3/", ink = Color(red: 0.10, green: 0.115, blue: 0.11)
    var body: some View {
        Rack(unitHeight: 270) { k in
            let style = KnobStyle(ink: ink, scale: k), on = model.controls[p + "power"]?.isOn == true, time = amount(model.controls[p + "reverb_time"]?.text) ?? 0
            HStack(spacing: 18 * k) {
                VStack(spacing: 10 * k) {
                    Meter(k: k, title: "SECONDS", marks: (0...6).map { (0.02 + 0.16 * Double($0), "\($0)") }, value: 0.02 + 0.16 * min(time, 6), lit: on).frame(width: 176 * k, height: 122 * k)
                    HStack {
                        VStack(alignment: .leading, spacing: 2 * k) { Print(text: "Plate", k: k, ink: ink, size: 15); Print(text: "Reverberation", k: k, ink: ink.opacity(0.75), size: 8.5) }
                        Spacer(minLength: 0)
                        RackSwitch(model: model, k: k, label: "ON", key: p + "power", ink: ink, name: "Reverb")
                    }.frame(width: 170 * k)
                }
                Rectangle().fill(ink.opacity(0.35)).frame(width: max(1, k)).padding(.vertical, 6 * k)
                VStack(spacing: 0) {
                    HStack(spacing: 8 * k) {
                        RackKnobs(model: model, prefix: p, items: [("DECAY", "reverb_time"), ("PRE-DELAY", "pre_delay"), ("MIX", "mix")], size: 62, style: style, ends: ["mix": ("DRY", "WET")])
                        RackPick(model: model, k: k, title: "Plate", key: p + "plate_a_b_c", ink: ink).fixedSize()
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 8 * k) {
                        RackKnobs(model: model, prefix: p, items: [("BASS", "bass"), ("TREBLE", "treble"), ("WIDTH", "width"), ("BALANCE", "balance"), ("MOD RATE", "mod_rate"), ("DEPTH", "mod_depth")], size: 34, style: style, zero: ["bass", "treble", "balance"])
                        RackPick(model: model, k: k, title: "Low cut", key: p + "input_filter", ink: ink).fixedSize()
                    }
                }.padding(.vertical, 8 * k)
            }
            .padding(.horizontal, 36 * k).padding(.vertical, 14 * k)
            .modifier(Plate(k: k, colors: [Color(red: 0.76, green: 0.775, blue: 0.735), Color(red: 0.655, green: 0.67, blue: 0.63)], turn: 80))
        }
    }
}
