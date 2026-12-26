import SwiftUI

/// The six footswitch modes described in the OX Stomp manual.
enum FootswitchMode: String, CaseIterable {
    case aOrB = "A | B", delayReverb = "Delay | Reverb", fourRigs = "A / B | C / D", abDelay = "A / B | Delay", abReverb = "A / B | Reverb", abEffects = "A / B | Effects"

    /// Position = the number the pedal uses in `right_footswitch_mode`. Checked on the pedal: 0 to 3 by its
    /// lights, 5 by pressing the right footswitch (delay and reverb flip together). It rejects 6.
    static let pedalOrder: [FootswitchMode] = [.aOrB, .delayReverb, .fourRigs, .abDelay, .abReverb, .abEffects]

    typealias Line = (text: String, lamp: Color?)
    private static let red = Color(red: 0.95, green: 0.27, blue: 0.22), green = Color(red: 0.36, green: 0.80, blue: 0.36)
    private static let pair: [Line] = [("Rig A On", red), ("Rig B On", green)]
    private static func toggle(_ what: String, _ color: Color) -> [Line] { [("\(what) On", color), ("\(what) Off", nil)] }

    var left: [Line] {
        switch self {
        case .aOrB: return Self.toggle("Rig A", Self.red)
        case .delayReverb: return Self.toggle("Delay", Self.red)
        default: return Self.pair
        }
    }
    var right: [Line] {
        switch self {
        case .aOrB: return Self.toggle("Rig B", Self.green)
        case .delayReverb, .abReverb: return Self.toggle("Reverb", Self.red)
        case .fourRigs: return [("Rig C On", Self.red), ("Rig D On", Self.green)]
        case .abDelay: return Self.toggle("Delay", Self.red)
        case .abEffects: return Self.toggle("Effects", Self.red)
        }
    }
    var detail: String {
        switch self {
        case .aOrB: return "The left footswitch turns Rig A on and off, the right one Rig B. With neither on, the pedal is bypassed."
        case .delayReverb: return "The left footswitch turns the delay on and off, the right one the reverb. Choose the rig with the RIG knob or from this app."
        case .fourRigs: return "The left footswitch switches between Rigs A and B, the right one between C and D. One rig is always on."
        case .abDelay: return "The left footswitch switches between Rigs A and B. The right one turns the delay on and off. One rig is always on."
        case .abReverb: return "The left footswitch switches between Rigs A and B. The right one turns the reverb on and off. One rig is always on."
        case .abEffects: return "The left footswitch switches between Rigs A and B. The right one flips delay and reverb together: if only one is on, they swap. One rig is always on."
        }
    }
    /// How many of the rigs A to D this mode uses.
    var rigs: Int { self == .delayReverb ? 0 : self == .fourRigs ? 4 : 2 }
}

struct FootswitchPage: View {
    @ObservedObject var model: OxModel

    var body: some View {
        let order = FootswitchMode.pedalOrder, mode = order.indices.contains(model.footswitchMode) ? order[model.footswitchMode] : nil
        HStack(spacing: 14) {
            Panel("RIG Knob") {
                VStack(spacing: 0) {
                    ForEach(model.rigKnob.indices, id: \.self) { i in
                        slot("\(i + 1)", model.rigKnob[i].title, lit: i == model.rigPosition, label: "RIG knob position \(i + 1)") {
                            // The first bank is the knob itself.
                            ForEach(model.banks.filter { $0.id != Bank.knob }) { bank in
                                Menu(bank.id) {
                                    ForEach(bank.presets.indices, id: \.self) { k in let p = bank.presets[k]
                                        Button { model.askAssign(p, to: i) } label: { if p.id == model.rigKnob[i].id { Label(p.title, systemImage: "checkmark") } else { Text(p.title) } }
                                    }
                                }
                            }
                        }.frame(maxHeight: .infinity)
                    }
                }
            }.frame(width: 272).disabled(model.saving)
            Panel("Footswitch Mode") {
                VStack(spacing: 10) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(FootswitchMode.allCases, id: \.self) { m in
                            Button { if let i = order.firstIndex(of: m) { model.setFootswitchMode(i) } } label: {
                                Text(m.rawValue).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(m == mode ? Theme.amber : Theme.dim)
                                    .padding(.vertical, 8).frame(maxWidth: .infinity).background(Key(pressed: m == mode)).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityAddTraits(m == mode ? .isSelected : [])
                        }
                    }
                    if let mode {
                        HStack(alignment: .top, spacing: 0) { side("Left", mode.left); Rectangle().fill(.white.opacity(0.07)).frame(width: 1, height: 66); side("Right", mode.right) }.frame(maxHeight: .infinity)
                        if mode.rigs > 0 {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 6) {
                                ForEach(0..<mode.rigs, id: \.self) { i in
                                    let letter = ["A", "B", "C", "D"][i]
                                    slot(letter, name(i), lit: true, label: "Rig \(letter)") {
                                        ForEach(model.rigKnob.indices, id: \.self) { k in
                                            Button { model.setRigSlot(i, k) } label: { let t = "\(k + 1) · \(model.rigKnob[k].title)"; if model.rigSlots.indices.contains(i), model.rigSlots[i] == k { Label(t, systemImage: "checkmark") } else { Text(t) } }
                                        }
                                    }
                                }
                            }.disabled(model.saving)
                        }
                        Text(mode.detail).font(.system(size: 12)).foregroundStyle(Theme.cream.opacity(0.85)).multilineTextAlignment(.center).lineSpacing(2).frame(maxWidth: 560).fixedSize(horizontal: false, vertical: true)
                        Text(mode == .aOrB ? "Choosing another mode loads the rig on that footswitch and turns the pedal on." : "In this mode, bypass the pedal with the switch on the Master channel.")
                            .font(.system(size: 11)).foregroundStyle(Theme.dim).multilineTextAlignment(.center)
                    } else {
                        Text("The pedal is using a mode this app doesn't know (\(model.footswitchMode)).").foregroundStyle(Theme.dim)
                    }
                }
            }
        }
    }

    private func slot<Items: View>(_ badge: String, _ title: String, lit: Bool, label: String, @ViewBuilder items: () -> Items) -> some View {
        Menu(content: items) {
            HStack(spacing: 10) {
                Text(badge).font(.system(size: 13, weight: .heavy, design: .rounded)).foregroundStyle(lit ? .black : Theme.dim).frame(width: 26, height: 26).background(Circle().fill(lit ? Theme.amber : Color.white.opacity(0.09)))
                Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.cream).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.dim)
            }
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.well).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.07)))).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel(label).accessibilityValue(title)
    }

    private func name(_ i: Int) -> String {
        guard model.rigSlots.indices.contains(i), model.rigKnob.indices.contains(model.rigSlots[i]) else { return "–" }
        return "\(model.rigSlots[i] + 1) · \(model.rigKnob[model.rigSlots[i]].title)"
    }

    private func side(_ title: String, _ lines: [FootswitchMode.Line]) -> some View {
        HStack(spacing: 22) {
            HexSwitch().frame(width: 70, height: 70)
            VStack(alignment: .leading, spacing: 5) {
                Text(title.uppercased()).font(Theme.label(10)).tracking(1.4).foregroundStyle(Theme.dim)
                ForEach(lines.indices, id: \.self) { i in
                    HStack(spacing: 9) {
                        Circle().fill(lines[i].lamp ?? Color(white: 0.22)).frame(width: 11, height: 11).overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 0.5)).shadow(color: (lines[i].lamp ?? .clear).opacity(0.9), radius: 5)
                        Text(lines[i].text).font(.system(size: 14, weight: .medium, design: .rounded))
                    }
                }
            }.frame(width: 110, alignment: .leading)
        }.frame(maxWidth: .infinity)
    }
}

/// Footswitch with its hexagonal nut, seen from above.
struct HexSwitch: View {
    var body: some View {
        Canvas { ctx, s in
            let c = CGPoint(x: s.width / 2, y: s.height / 2), r = min(s.width, s.height) / 2 - 5
            func disc(_ k: CGFloat, dy: CGFloat = 0) -> Path { Path(ellipseIn: CGRect(x: c.x - r * k, y: c.y - r * k + dy, width: 2 * r * k, height: 2 * r * k)) }
            func metal(_ v: [Double]) -> Gradient { Gradient(colors: v.map { Color(red: $0, green: $0 * 0.985, blue: $0 * 0.96) }) }
            var shadow = ctx; shadow.addFilter(.blur(radius: 5)); shadow.fill(disc(1, dy: 5), with: .color(.black.opacity(0.7)))
            ctx.fill(disc(1), with: .conicGradient(metal([0.42, 0.72, 0.38, 0.62, 0.33, 0.68, 0.42]), center: c, angle: .degrees(20)))
            ctx.stroke(disc(1), with: .color(.black.opacity(0.6)), lineWidth: 1)
            var hex = Path()
            for i in 0..<6 { let a = Double(i) * .pi / 3 + .pi / 6, p = CGPoint(x: c.x + cos(a) * r * 0.93, y: c.y + sin(a) * r * 0.93); if i == 0 { hex.move(to: p) } else { hex.addLine(to: p) } }
            hex.closeSubpath()
            ctx.fill(hex, with: .linearGradient(metal([0.80, 0.50, 0.66, 0.34]), startPoint: CGPoint(x: c.x - r * 0.5, y: c.y - r), endPoint: CGPoint(x: c.x + r * 0.5, y: c.y + r)))
            ctx.stroke(hex, with: .color(.black.opacity(0.45)), lineWidth: 1)
            ctx.fill(disc(0.70), with: .color(.black.opacity(0.45)))
            ctx.fill(disc(0.66), with: .conicGradient(metal([0.55, 0.95, 0.6, 0.45, 0.88, 0.55]), center: c, angle: .degrees(-50)))
            ctx.fill(disc(0.56), with: .radialGradient(metal([0.98, 0.74, 0.50]), center: CGPoint(x: c.x - r * 0.16, y: c.y - r * 0.2), startRadius: 0, endRadius: r * 0.72))
            ctx.stroke(disc(0.56), with: .color(.black.opacity(0.25)), lineWidth: 0.8)
        }.accessibilityHidden(true)
    }
}
