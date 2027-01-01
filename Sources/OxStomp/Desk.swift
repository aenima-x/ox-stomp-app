import SwiftUI

/// The mixer: a small console with wooden ends, one strip per channel, always visible under the pages.
/// Everything is laid out at one size and scaled together, so a larger window makes a larger console with the same proportions.
struct Desk: View {
    @ObservedObject var model: OxModel
    let height: CGFloat
    static let full = CGSize(width: 942, height: 337), side: CGFloat = 22, strip: CGFloat = 238, master: CGFloat = 184
    private static let least: CGFloat = 309 // fits the narrowest window
    private var k: CGFloat { height / Self.full.height }

    /// As tall as the width can fill, as long as the pages above keep enough room.
    static func height(in space: CGSize) -> CGFloat {
        max(least, min(space.width / full.width * full.height, space.height - 398, space.height * 0.47))
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            WoodSide().frame(width: Self.side * k)
            HStack(spacing: 0) {
                mic(0).frame(width: Self.strip * k)
                seam
                mic(1).frame(width: Self.strip * k)
                seam
                room.frame(width: Self.strip * k)
                seam
                MasterStrip(model: model, k: k).frame(width: Self.master * k)
            }
            .frame(height: height - 6 * k)
            .background { bed }
            .clipped()
            WoodSide(left: false, flip: true).frame(width: Self.side * k)
        }
        .frame(height: height)
        .background { Rectangle().fill(.black).padding(.top, 8 * k).shadow(color: .black.opacity(0.7), radius: 9, y: -3) } // behind, or the lettering would get it too
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [Color(red: 0.045, green: 0.037, blue: 0.033), Color(red: 0.09, green: 0.074, blue: 0.066)], startPoint: .top, endPoint: .bottom))
    }

    /// Engraved line between strips; it takes no room.
    private var seam: some View { HStack(spacing: 0) { Rectangle().fill(.black.opacity(0.45)); Rectangle().fill(.white.opacity(0.5)) }.frame(width: 2).padding(.bottom, 37 * k).padding(.horizontal, -1) }

    /// Aluminium, the tape the names are written on, and the arm rest.
    private var bed: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(white: 0.76), Color(white: 0.69)], startPoint: .top, endPoint: .bottom)
            Materials.brushed.resizable()
            LinearGradient(stops: [.init(color: .white.opacity(0), location: 0.05), .init(color: .white.opacity(0.26), location: 0.24), .init(color: .white.opacity(0), location: 0.42), .init(color: .black.opacity(0.05), location: 0.6), .init(color: .white.opacity(0.2), location: 0.8), .init(color: .black.opacity(0.05), location: 1)], startPoint: .leading, endPoint: .trailing)
            VStack(spacing: 0) {
                Rectangle().fill(.white.opacity(0.65)).frame(height: 1)
                Spacer()
                LinearGradient(colors: [Color(red: 0.97, green: 0.955, blue: 0.915), Color(red: 0.905, green: 0.89, blue: 0.84)], startPoint: .top, endPoint: .bottom).frame(height: 25 * k).shadow(color: .black.opacity(0.4), radius: 1.5, y: 1)
                LinearGradient(colors: [Color(white: 0.23), Color(white: 0.08), Color(white: 0.02)], startPoint: .top, endPoint: .bottom).frame(height: 12 * k)
            }
        }
    }

    private func mic(_ i: Int) -> some View {
        let p = "AUX \(i + 1)/", target: OxModel.EQTarget = i == 0 ? .mic1 : .mic2, mics = model.controls["AUX \(i + 1)/effect_0/mic"]?.options ?? [], mic = mics.indices.contains(model.mics[i]) ? mics[model.mics[i]] : nil
        return Strip(model: model, k: k, title: "Mic \(i + 1)", target: target, outputs: [p], pan: ("Pan", [p + "out/pan"]),
                     chooser: Chooser(label: "mic \(i + 1)", options: mics.map(Gear.mic), index: model.mics[i], scale: k) { model.setMic(i, $0) },
                     portrait: MicPortrait(id: Art.mics.indices.contains(model.mics[i]) ? Art.mics[model.mics[i]] : "57", muted: model.controls[p + "out/mute"]?.isOn == true, width: 46 * k, height: 132 * k),
                     note: mic.flatMap { Gear.micNotes[$0] }) {
            CapSwitch(model: model, k: k, art: "switch_off_axis", label: "OFF\nAXIS", name: "Mic \(i + 1) off axis", keys: [p + "effect_0/axis"], inverted: true)
            CapSwitch(model: model, k: k, art: "switch_lo_cut", label: "LO\nCUT", name: "Mic \(i + 1) low cut", keys: [p + "effect_0/hp"])
        }
    }

    private var room: some View {
        let sides = ["AUX 3/", "AUX 4/"], index = model.controls["AUX 3/effect_0/room_mic"]?.index ?? 0, shown = Art.room.indices.contains(index) ? Art.room[index] : Art.room[0]
        return Strip(model: model, k: k, title: "Room", target: .room, outputs: sides, pan: ("Balance", sides.map { $0 + "effect_0/room_balance" }),
                     chooser: Chooser(label: "room mic", options: Gear.roomMics, index: index, scale: k) { model.choose(sides.map { $0 + "effect_0/room_mic" }, $0) },
                     portrait: MicPortrait(id: shown.id, gear: Art.gearRoom.indices.contains(index) ? Art.gearRoom[index] : nil, pair: shown.pair, muted: model.controls["AUX 3/out/mute"]?.isOn == true, width: 46 * k, height: 132 * k),
                     note: Gear.roomNotes.indices.contains(index) ? Gear.roomNotes[index] : nil) {
            CapSwitch(model: model, k: k, art: "switch_damp", label: "DAMP", name: "Room damping", keys: sides.map { $0 + "effect_0/room_damp" })
            CapSwitch(model: model, k: k, art: "switch_lo_cut", label: "LO\nCUT", name: "Room low cut", keys: sides.map { $0 + "effect_0/room_hp" })
        }
    }
}

/// The channel's name, by hand, on the tape.
private struct Scribble: View {
    let text: String, k: CGFloat
    var body: some View {
        Text(text).font(.custom("MarkerFelt-Wide", size: 17 * k)).foregroundStyle(Color(red: 0.09, green: 0.09, blue: 0.11)).lineLimit(1)
            .rotationEffect(.degrees(-1)).frame(maxWidth: .infinity).frame(height: 25 * k).padding(.bottom, 12 * k)
    }
}

/// One channel: its mic, fader, pan and switches. The room is two linked outputs.
private struct Strip<Switches: View>: View {
    @ObservedObject var model: OxModel
    let k: CGFloat, title: String, target: OxModel.EQTarget, outputs: [String], pan: (label: String, keys: [String])
    let chooser: Chooser, portrait: MicPortrait, note: Gear.Note?
    @ViewBuilder let switches: Switches

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8 * k) {
                chooser
                HStack(spacing: 0) {
                    if let note {
                        Info(name: "About \(chooser.label)", note: note, edge: .top) { open in
                            portrait.overlay(alignment: .topTrailing) { Image(systemName: "info.circle").font(.system(size: 10 * k, weight: .semibold)).foregroundStyle(open ? Theme.amber : .white.opacity(0.6)).padding(4 * k) }
                        }
                    } else { portrait }
                    Spacer(minLength: 0)
                    Fader(model: model, label: "\(title) volume", keys: outputs.map { $0 + "out/gain" }, k: k, dark: model.controls[outputs[0] + "out/mute"]?.isOn == true)
                    Spacer(minLength: 0)
                    VStack(spacing: 0) {
                        Knob(model: model, label: pan.label, keys: pan.keys, size: 34 * k, centered: true, pan: true, name: "\(title) \(pan.label.lowercased())", style: .init(ink: Color(white: 0.11), metal: true, scale: k))
                        Spacer(minLength: 0)
                        VStack(alignment: .leading, spacing: 4 * k) {
                            EffectKey(k: k, label: "EQ", name: "\(title) equalizer", on: model.controls[target.prefixes[0] + "master_enable"]?.isOn == true, showing: model.tab == .eq && model.eqTarget == target) {
                                model.set(target.prefixes.map { $0 + "master_enable" }, $0 ? 1 : 0)
                            } show: { model.eqTarget = target; model.tab = .eq }.padding(.leading, 42 * k)
                            HStack(spacing: 0) { switches }
                            HStack(spacing: 0) {
                                let channels = outputs.map { String($0.dropLast()) }
                                CapButton(k: k, art: "switch_mute", label: "MUTE", name: "\(title) mute", on: model.isMuted(channels[0]), red: true) { model.setMute(channels, $0) }
                                CapButton(k: k, art: "switch_solo", label: "SOLO", name: "\(title) solo", on: model.solo.contains(channels[0])) { model.setSolo(channels, $0) }
                            }
                        }.frame(width: 94 * k, alignment: .leading)
                    }.frame(width: 94 * k)
                }.frame(maxHeight: .infinity)
            }.padding(.horizontal, 10 * k).padding(.top, 10 * k).padding(.bottom, 8 * k)
            Scribble(text: title, k: k)
        }
    }
}

/// Output level, bypass and the effects, which all work on the whole mix. They are listed in the order the sound goes through them.
private struct MasterStrip: View {
    @ObservedObject var model: OxModel
    let k: CGFloat

    /// One of the main switch's two positions, darker when the lever points at it.
    private func position(_ text: String, _ here: Bool) -> some View {
        Text(text).font(.system(size: 10 * k, weight: .heavy, design: .rounded)).tracking(0.6 * k).foregroundStyle(Color(white: 0.1).opacity(here ? 1 : 0.38)).fixedSize()
    }

    private func power(_ label: String, _ key: String, _ tab: OxModel.Tab) -> some View {
        EffectKey(k: k, label: label.uppercased(), name: label, on: model.controls[key]?.isOn == true, showing: model.tab == tab) { model.set([key], $0 ? 1 : 0) } show: { model.tab = tab }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Fader(model: model, label: "Output", keys: ["MASTER/out/gain"], k: k, dark: model.bypassed)
                Spacer(minLength: 0)
                VStack(spacing: 0) {
                    Button { model.setBypass(!model.bypassed) } label: {
                        VStack(spacing: 4 * k) {
                            Lamp(on: !model.bypassed, size: 10 * k, color: Theme.red).padding(1.5 * k).background(Circle().fill(Color(white: 0.13)))
                            position("ACTIVE", !model.bypassed)
                            BatSwitch(up: !model.bypassed, k: k)
                            position("BYPASS", model.bypassed)
                        }.frame(width: 80 * k).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(model.bypassed ? "Turn the pedal on" : "Bypass the pedal")
                    .accessibilityLabel("Pedal").accessibilityValue(model.bypassed ? "Bypassed" : "Active").accessibilityAddTraits(.isToggle)
                    Spacer(minLength: 0)
                    // Printed on the metal, in the pedal's brown.
                    Logo(color: Color(red: 0.36, green: 0.215, blue: 0.12), width: 96 * k).shadow(color: .white.opacity(0.35), radius: 0, y: 0.6 * k)
                    Spacer(minLength: 0)
                    VStack(spacing: 4 * k) {
                        HStack(spacing: 0) {
                            EffectKey(k: k, label: "EQ", name: "Master equalizer", on: model.controls["MASTER/effect_0/master_enable"]?.isOn == true, showing: model.tab == .eq && model.eqTarget == .master) {
                                model.set(["MASTER/effect_0/master_enable"], $0 ? 1 : 0)
                            } show: { model.eqTarget = .master; model.tab = .eq }
                            EffectKey(k: k, label: "COMP", name: "Compressor", on: model.compressorOn, showing: model.tab == .comp) { model.setCompressor($0) } show: { model.tab = .comp }
                        }
                        HStack(spacing: 0) { power("Delay", "MASTER/effect_2/power", .delay); power("Reverb", "MASTER/effect_3/power", .reverb) }
                    }
                }.frame(width: 104 * k)
            }.padding(.horizontal, 10 * k).padding(.top, 10 * k).padding(.bottom, 8 * k)
            Scribble(text: "Master", k: k)
        }
    }
}

/// A chrome toggle switch with a bat lever, like an amplifier's power switch. The lever points at the position it is in.
private struct BatSwitch: View {
    let up: Bool, k: CGFloat
    static let size = CGSize(width: 50, height: 74)

    private struct Hexagon: Shape {
        func path(in r: CGRect) -> Path {
            Path { p in
                p.addLines((0..<6).map { let a = Double($0) * .pi / 3; return CGPoint(x: r.midX + r.width / 2 * cos(a), y: r.midY + r.width / 2 * sin(a)) })
                p.closeSubpath()
            }
        }
    }
    /// Thin where it leaves the bushing at the bottom, thick and round at the tip.
    private struct Bat: Shape {
        func path(in r: CGRect) -> Path {
            let tip = r.width / 2, neck = r.width * 0.27
            return Path { p in
                p.move(to: CGPoint(x: r.midX - neck, y: r.maxY))
                p.addLine(to: CGPoint(x: r.minX, y: r.minY + tip))
                p.addArc(center: CGPoint(x: r.midX, y: r.minY + tip), radius: tip, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                p.addLine(to: CGPoint(x: r.midX + neck, y: r.maxY))
                p.addArc(center: CGPoint(x: r.midX, y: r.maxY), radius: neck, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
            }
        }
    }

    var body: some View {
        let chrome = LinearGradient(stops: [.init(color: Color(white: 0.30), location: 0), .init(color: Color(white: 0.72), location: 0.16), .init(color: .white, location: 0.34), .init(color: Color(white: 0.80), location: 0.48),
                                            .init(color: Color(white: 0.34), location: 0.66), .init(color: Color(white: 0.58), location: 0.86), .init(color: Color(white: 0.24), location: 1)], startPoint: .leading, endPoint: .trailing)
        let length = 36 * k
        ZStack {
            // Washer, nut and the bushing the lever comes out of.
            Circle().fill(LinearGradient(colors: [Color(white: 0.93), Color(white: 0.56)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Circle().strokeBorder(.black.opacity(0.45), lineWidth: 0.7 * k)).frame(width: 40 * k, height: 40 * k).shadow(color: .black.opacity(0.5), radius: 2.5 * k, x: 1.2 * k, y: 2 * k)
            Hexagon().fill(AngularGradient(colors: [0.62, 0.42, 0.70, 0.95, 0.80, 0.50, 0.62].map { Color(white: $0) }, center: .center))
                .overlay(Hexagon().stroke(.black.opacity(0.55), lineWidth: 0.8 * k)).frame(width: 32 * k, height: 32 * k).shadow(color: .black.opacity(0.45), radius: 1 * k, y: 1 * k)
            Circle().fill(LinearGradient(colors: [Color(white: 0.45), Color(white: 0.85)], startPoint: .top, endPoint: .bottom)).frame(width: 19 * k, height: 19 * k)
            Circle().fill(RadialGradient(colors: [.black, Color(white: 0.16)], center: .center, startRadius: 2 * k, endRadius: 8 * k)).frame(width: 15 * k, height: 15 * k)
            // Turned over through its middle, it is seen end on halfway, as a real lever is.
            Bat().fill(chrome)
                .overlay(Bat().fill(LinearGradient(stops: [.init(color: .white.opacity(0.35), location: 0), .init(color: .clear, location: 0.3), .init(color: .black.opacity(0.45), location: 1)], startPoint: .top, endPoint: .bottom)))
                .overlay(Bat().stroke(.black.opacity(0.6), lineWidth: 0.7 * k))
                .frame(width: 14 * k, height: length).offset(y: -length / 2 + 2 * k)
                .frame(width: Self.size.width * k, height: Self.size.height * k)
                .scaleEffect(y: up ? 1 : -1).shadow(color: .black.opacity(0.55), radius: 2 * k, x: 2.5 * k, y: 2.5 * k)
                .animation(.easeInOut(duration: 0.12), value: up)
        }
        .frame(width: Self.size.width * k, height: Self.size.height * k)
    }
}

/// A square push button that lights up when it is on. Its face is a picture with both states, or lettering in the same style.
struct Cap: View {
    let k: CGFloat, label: String, on: Bool
    var art: String? = nil, red = false
    var body: some View {
        Group {
            if let art, let image = Art.desk(art) {
                Image(nsImage: image).resizable().interpolation(.high).frame(width: 42 * k, height: 84 * k).frame(width: 42 * k, height: 42 * k, alignment: on ? .bottom : .top).clipped()
            } else {
                let shape = RoundedRectangle(cornerRadius: 3.5 * k), size: CGFloat = label.contains("\n") ? 9.5 : label.count < 3 ? 14 : label.count < 6 ? 10 : 8.4
                shape.fill(on ? AnyShapeStyle(RadialGradient(colors: red ? [Color(red: 1, green: 0.96, blue: 0.96), Color(red: 1, green: 0.80, blue: 0.79)] : [Color(red: 1, green: 0.995, blue: 0.955), Color(red: 1, green: 0.95, blue: 0.83)], center: .center, startRadius: 2, endRadius: 20 * k))
                             : AnyShapeStyle(LinearGradient(colors: [Color(red: 0.63, green: 0.62, blue: 0.60), Color(red: 0.51, green: 0.505, blue: 0.48)], startPoint: .top, endPoint: .bottom)))
                    .overlay(shape.inset(by: 1.2 * k).strokeBorder(.white.opacity(on ? 0 : 0.2), lineWidth: 1))
                    .overlay(shape.strokeBorder(.black.opacity(0.93), lineWidth: 1.5 * k))
                    .overlay(Text(label).font(.custom("HelveticaNeue-CondensedBold", size: size * k)).multilineTextAlignment(.center).foregroundStyle(red && on ? Color(red: 0.45, green: 0, blue: 0) : .black).fixedSize())
                    .frame(width: 30.5 * k, height: 30.5 * k)
                    .background { shape.fill(.black).shadow(color: on ? Color(red: 1, green: 0.94, blue: 0.76).opacity(0.9) : .black.opacity(0.5), radius: (on ? 4 : 1) * k, x: on ? 0 : 1.2 * k, y: on ? 0 : 1.8 * k) }
                    .frame(width: 42 * k, height: 42 * k)
            }
        }.contentShape(Rectangle())
    }
}

private struct CapSwitch: View {
    @ObservedObject var model: OxModel
    let k: CGFloat, art: String, label: String, name: String, keys: [String]
    var inverted = false
    var body: some View {
        if let c = model.controls[keys[0]] {
            let on = c.isOn != inverted
            CapButton(k: k, art: art, label: label, name: name, on: on) { model.set(keys, $0 != inverted ? 1 : 0) }
        }
    }
}

private struct CapButton: View {
    let k: CGFloat, art: String, label: String, name: String, on: Bool
    var red = false
    let turn: (Bool) -> Void
    var body: some View {
        Button { turn(!on) } label: { Cap(k: k, label: label, on: on, art: art, red: red) }
            .buttonStyle(.plain).help(name).accessibilityLabel(name).accessibilityValue(on ? "On" : "Off").accessibilityAddTraits(.isToggle)
    }
}

/// Two buttons in one: the cap switches the effect on and off, the arrow opens its settings.
private struct EffectKey: View {
    let k: CGFloat, label: String, name: String, on: Bool, showing: Bool, turn: (Bool) -> Void, show: () -> Void
    init(k: CGFloat, label: String, name: String, on: Bool, showing: Bool, turn: @escaping (Bool) -> Void, show: @escaping () -> Void) {
        self.k = k; self.label = label; self.name = name; self.on = on; self.showing = showing; self.turn = turn; self.show = show
    }
    var body: some View {
        HStack(spacing: 0) {
            Button { turn(!on) } label: { Cap(k: k, label: label, on: on) }
                .buttonStyle(.plain).help("Turn the \(name.prefix(1).lowercased() + name.dropFirst()) \(on ? "off" : "on")")
                .accessibilityLabel(name).accessibilityValue(on ? "On" : "Off").accessibilityAddTraits(.isToggle)
            Button(action: show) {
                Image(systemName: "chevron.right").font(.system(size: 7.5 * k, weight: .heavy)).foregroundStyle(showing ? Theme.amber : Color(white: 0.78))
                    .frame(width: 10 * k, height: 30 * k).background(RoundedRectangle(cornerRadius: 2.5 * k).fill(Color(white: showing ? 0.05 : 0.17)).shadow(color: .white.opacity(0.5), radius: 0, y: 1))
                    .frame(height: 42 * k).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Show its settings").accessibilityLabel("\(name) settings").accessibilityAddTraits(showing ? .isSelected : [])
        }.frame(width: 52 * k)
    }
}

/// A level control bound to one or more linked pedal outputs. The cap follows the mouse; hold Option for fine steps.
struct Fader: View {
    @ObservedObject var model: OxModel
    let label: String, keys: [String]
    var k: CGFloat = 1, dark = false
    @StateObject private var drag = KnobDrag()
    @StateObject private var typing = Typing()
    static let margin: CGFloat = 30 // half a cap, so it never leaves the frame
    /// The pedal's levels are linear in dB: every recorded one fits this, from -8 to 6.5 dB. The bottom is silence.
    static func position(_ db: Double) -> Double { (db + 43) / 55 }

    var body: some View {
        if let c = model.controls[keys[0]] {
            let silent = c.normalized < 0.001
            VStack(spacing: 1) {
                GeometryReader { g in
                    FaderFace(value: c.normalized, k: k)
                        .overlay(DragSurface(
                            began: { drag.value = model.controls[keys[0]]?.normalized ?? 0; model.setEditing(keys, true) },
                            moved: { _, dy, fine in
                                drag.value += Double(dy / max(g.size.height - 2 * Self.margin * k, 1)) * (fine ? 0.15 : 1)
                                model.set(keys, drag.value)
                            },
                            ended: { model.setEditing(keys, false) }))
                }
                .help("Drag up or down. Hold Option for fine control.")
                Reading(model: model, name: label, keys: keys, text: silent ? "−∞" : c.shown, font: .system(size: 11.5 * k, weight: .semibold, design: .monospaced), ink: Color(white: 0.11).opacity(dark ? 0.5 : 1), k: k, typing: typing)
            }
            .frame(width: 70 * k)
            .accessibilityElement(children: typing.open ? .contain : .ignore).accessibilityLabel(label).accessibilityValue(silent ? "Silent" : c.shown)
            .accessibilityAdjustableAction { model.set(keys, c.normalized + ($0 == .increment ? 0.02 : -0.02)) }
        }
    }
}

private struct FaderFace: View {
    let value: Double, k: CGFloat
    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: k, y: k)
            let h = size.height / k, margin = Fader.margin, x: CGFloat = 44, travel = h - 2 * margin, ink = Color(white: 0.12)
            func y(_ v: Double) -> CGFloat { margin + travel * CGFloat(1 - min(max(v, 0), 1)) }
            for db in [12.0, 6, 0, -6, -12, -20, -30, -43] {
                let at = y(Fader.position(db)), zero = db == 0
                ctx.fill(Path(CGRect(x: 27, y: at - (zero ? 1 : 0.5), width: 11, height: zero ? 2 : 1)), with: .color(ink.opacity(zero ? 1 : 0.7)))
                ctx.draw(Text(db == -43 ? "∞" : "\(Int(abs(db)))").font(.system(size: 9.5, weight: zero ? .heavy : .semibold, design: .rounded)).foregroundColor(ink), at: CGPoint(x: 23, y: at), anchor: .trailing)
            }
            func slot(_ grow: CGFloat, _ d: CGFloat) -> Path { Path(roundedRect: CGRect(x: x - 3 - grow + d, y: margin - 5 - grow + d, width: 6 + 2 * grow, height: travel + 10 + 2 * grow), cornerRadius: 3 + grow) }
            ctx.fill(slot(1, 0.8), with: .color(.white.opacity(0.75)))
            ctx.fill(slot(0.8, 0), with: .color(.black.opacity(0.45)))
            ctx.fill(slot(0, 0), with: .color(Color(white: 0.035)))

            let at = y(value)
            if let cap = Art.desk("fader") {
                ctx.draw(Image(nsImage: cap), in: CGRect(x: 28, y: at - 29.5, width: 36, height: 65.5))
            } else {
                let r = CGRect(x: x - 16, y: at - 28, width: 32, height: 56), shape = Path(roundedRect: r, cornerRadius: 4)
                ctx.fill(shape.offsetBy(dx: 4, dy: 5), with: .color(.black.opacity(0.35)))
                ctx.fill(shape, with: .linearGradient(Gradient(colors: [0.1, 0.5, 0.36, 0.6, 0.36, 0.5, 0.1].map { Color(white: $0) }), startPoint: CGPoint(x: x, y: r.minY), endPoint: CGPoint(x: x, y: r.maxY)))
                ctx.fill(Path(CGRect(x: r.minX, y: at - 1.5, width: r.width, height: 3)), with: .color(.white))
            }
        }
    }
}
