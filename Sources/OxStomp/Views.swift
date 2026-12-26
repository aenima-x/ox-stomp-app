import SwiftUI

struct ContentView: View {
    /// The least it needs with the presets showing.
    static let width: CGFloat = 1100
    @ObservedObject var model: OxModel

    var body: some View {
        Group {
            switch model.status {
            case .connected:
                HStack(spacing: 0) {
                    if model.showsPresets { PresetList(model: model).frame(width: PresetList.width).transition(.move(edge: .leading)) }
                    VStack(spacing: 0) { Header(model: model); Editor(model: model) }
                }
                .clipped()
            case .loading: Waiting(title: "Reading the pedal…", detail: "This takes a couple of seconds.", busy: true)
            case .searching: Waiting(title: "Connect your OX Stomp", detail: "Power it on and connect it to your Mac with a USB-C data cable.", busy: true)
            case .failed(let why): Waiting(title: "Couldn't Connect", detail: why + " Retrying…", busy: false)
            }
        }
        .frame(minWidth: Self.width - (model.showsPresets ? 0 : PresetList.width), minHeight: 790)
        .sheet(isPresented: Binding(get: { model.prompt != nil }, set: { if !$0 { model.prompt = nil } })) {
            if let p = model.prompt { PromptSheet(model: model, prompt: p) }
        }
        .background(Theme.background.ignoresSafeArea())
        .ignoresSafeArea(edges: .top)
        .foregroundStyle(Theme.cream)
        .tint(Theme.amber)
        .preferredColorScheme(.dark)
    }
}

struct Waiting: View {
    let title: String, detail: String, busy: Bool
    var body: some View {
        VStack(spacing: 14) {
            CabinetScene(cab: "2x12_ace_top", mics: []).frame(width: 440, height: 240)
            Text(title).font(.system(size: 22, weight: .bold, design: .rounded))
            Text(detail).foregroundStyle(Theme.dim).multilineTextAlignment(.center).frame(maxWidth: 420)
            if busy { ProgressView().controlSize(.small) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Shows or hides the preset column. Kept below the title bar, which would take its clicks.
struct PresetToggle: View {
    @ObservedObject var model: OxModel

    /// The window doesn't grow by itself when its contents need more room, so a narrow one is widened first.
    static func toggle(_ model: OxModel) {
        if !model.showsPresets, let w = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && $0.sheetParent == nil }), w.frame.width < ContentView.width {
            var f = w.frame
            f.size.width = ContentView.width
            if let screen = w.screen?.visibleFrame { f.origin.x = max(screen.minX, min(f.minX, screen.maxX - f.width)) }
            w.setFrame(f, display: true)
        }
        withAnimation(.easeInOut(duration: 0.2)) { model.togglePresets() }
    }
    var body: some View {
        Button { Self.toggle(model) } label: {
            Image(systemName: "sidebar.left").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.dim).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(model.showsPresets ? "Hide the presets (⌃⌘S)" : "Show the presets (⌃⌘S)")
        .accessibilityLabel(model.showsPresets ? "Hide Presets" : "Show Presets")
    }
}

struct PresetList: View {
    static let width: CGFloat = 236
    @ObservedObject var model: OxModel
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) { HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.dim)
                TextField("Search presets", text: $model.search).textFieldStyle(.plain)
            }
            .font(.system(size: 12)).padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.well).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.08))))
                PresetToggle(model: model)
            }
            .padding(.leading, 12).padding(.trailing, 8).padding(.top, 38).padding(.bottom, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(model.visibleBanks) { bank in
                        Text(bank.id.uppercased()).font(Theme.label(10)).tracking(1.4).foregroundStyle(Theme.dim).padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 4)
                        // Ids must be unique across banks, or the lazy stack leaves gaps.
                        ForEach(bank.presets.indices.map { (id: "\(bank.id)/\($0)", i: $0) }, id: \.id) { e in row(bank.presets[e.i], number: bank.id == Bank.knob ? e.i + 1 : nil) }
                    }
                }
                .padding(.horizontal, 8).padding(.bottom, 14)
            }
        }
        .background(Color.black.opacity(0.28))
        .overlay(alignment: .trailing) { Rectangle().fill(.white.opacity(0.06)).frame(width: 1) }
    }

    private func row(_ p: Preset, number: Int?) -> some View {
        let active = p.id == model.currentPreset
        return Button { model.load(p) } label: {
            HStack(spacing: 8) {
                if let number { Text("\(number)").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(active ? .black : Theme.dim).frame(width: 18, height: 18).background(Circle().fill(active ? Theme.amber : Color.white.opacity(0.08))) }
                Text(p.title).font(.system(size: 12.5, weight: active ? .semibold : .regular)).foregroundStyle(active ? Theme.amber : Theme.cream.opacity(0.88)).lineLimit(1)
                Spacer(minLength: 0)
                if active && number == nil { Lamp(on: true, size: 7) }
            }
            .padding(.horizontal, 10).padding(.vertical, 5.5)
            .background(RoundedRectangle(cornerRadius: 6).fill(active ? Theme.amber.opacity(0.13) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
        .contextMenu { if !p.id.isEmpty { PresetActions(model: model, preset: p) } }
    }
}

struct Header: View {
    @ObservedObject var model: OxModel
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                if !model.showsPresets { PresetToggle(model: model).padding(.trailing, -8) }
                VStack(alignment: .leading, spacing: 5) {
                    Text(model.currentPresetName.isEmpty ? "No Preset" : model.currentPresetName).font(.system(size: 25, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                    HStack(spacing: 6) { Lamp(on: true, size: 6); Text("OX Stomp connected · firmware \(model.firmware)").font(.system(size: 11)).foregroundStyle(Theme.dim) }
                }
                Spacer(minLength: 0)
                SaveBar(model: model)
                Knob(model: model, label: "Output", keys: ["MASTER/out/gain"], size: 46)
                Button { model.setBypass(!model.bypassed) } label: {
                    VStack(spacing: 7) {
                        Lamp(on: !model.bypassed, size: 11)
                        Footswitch().frame(width: 46, height: 46)
                        Text(model.bypassed ? "Bypassed" : "Active").font(Theme.label(11)).foregroundStyle(model.bypassed ? Theme.dim : Theme.amber)
                    }.frame(width: 70).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(model.bypassed ? "Turn the pedal on" : "Bypass the pedal")
                .accessibilityLabel("Pedal").accessibilityValue(model.bypassed ? "Bypassed" : "Active")
            }
            .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 4)
            if let n = model.notice {
                HStack { Image(systemName: "exclamationmark.triangle.fill"); Text(n); Spacer(); Button("Dismiss") { model.notice = nil } }
                    .font(.callout).padding(10).background(Color.red.opacity(0.3))
            }
            HStack(spacing: 4) {
                ForEach(OxModel.Tab.allCases, id: \.self) { t in
                    let active = t == model.tab
                    Button { model.tab = t } label: {
                        VStack(spacing: 7) {
                            Text(t.rawValue.uppercased()).font(Theme.label(12)).tracking(1.3).foregroundStyle(active ? Theme.amber : Theme.dim)
                            Capsule().fill(active ? Theme.amber : .clear).frame(height: 2).shadow(color: active ? Theme.amber : .clear, radius: 4)
                        }.padding(.top, 8).frame(maxWidth: .infinity).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
                }
            }.padding(.horizontal, 20)
            Rectangle().fill(.white.opacity(0.07)).frame(height: 1)
        }
    }
}

/// Domed metal footswitch.
struct Footswitch: View {
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(white: 0.30), Color(white: 0.08)], startPoint: .top, endPoint: .bottom)).shadow(color: .black.opacity(0.7), radius: 4, y: 3)
            Circle().fill(AngularGradient(colors: [0.45, 0.85, 0.5, 0.35, 0.75, 0.45].map { Color(white: $0) }, center: .center)).padding(6)
            Circle().fill(RadialGradient(colors: [Color(white: 0.95), Color(white: 0.55), Color(white: 0.33)], center: UnitPoint(x: 0.38, y: 0.3), startRadius: 1, endRadius: 22)).padding(9)
        }
    }
}

struct Editor: View {
    @ObservedObject var model: OxModel
    var body: some View {
        GeometryReader { g in ScrollView {
            Group {
                switch model.tab {
                case .cab: CabPage(model: model, height: g.size.height)
                case .eq: EQPage(model: model)
                case .comp: CompPage(model: model)
                case .delay: DelayPage(model: model)
                case .reverb: ReverbPage(model: model)
                case .pedal: FootswitchPage(model: model)
                }
            }.padding(18).frame(maxWidth: .infinity, alignment: .topLeading)
        } }
    }
}

/// Evenly spaced knobs.
struct Knobs: View {
    @ObservedObject var model: OxModel
    let prefixes: [String], items: [(label: String, id: String)]
    var size: CGFloat = 58
    var centered: Set<String> = []
    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            ForEach(items, id: \.id) { k in Knob(model: model, label: k.label, keys: prefixes.map { $0 + k.id }, size: size, centered: centered.contains(k.id)).frame(maxWidth: .infinity) }
        }
    }
}

struct Pick: View {
    @ObservedObject var model: OxModel
    let label: String, keys: [String]
    var titles: [String]?
    var body: some View {
        if let c = model.controls[keys[0]] {
            VStack(alignment: .leading, spacing: 6) {
                Text(label).font(Theme.label(11)).foregroundStyle(Theme.dim)
                KeyRow(options: titles ?? c.options, index: c.index) { model.choose(keys, $0) }
            }
        }
    }
}

// MARK: Pages

struct CabPage: View {
    @ObservedObject var model: OxModel
    let height: CGFloat
    static let roomMics = ["Condenser Stereo", "Ribbon Stereo", "Condenser Mono", "Condenser 67 Mono", "Ribbon 84 Mono", "Ribbon 121 Mono"]
    static func pretty(_ s: String) -> String {
        if s == "direct" { return "Direct" }
        let t = s.replacingOccurrences(of: "_", with: " ")
        return t == s ? s : t.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
    private func options(_ key: String) -> [String] { model.controls[key]?.options ?? [] }
    private func placed(_ i: Int) -> CabinetScene.Mic {
        let p = "AUX \(i + 1)/"
        return .init(index: model.mics[i], offAxis: model.controls[p + "effect_0/axis"]?.isOn == false, muted: model.controls[p + "out/mute"]?.isOn == true)
    }

    var body: some View {
        let cabs = options("AUX 1/effect_0/cab"), scene = min(max(height - 386, 236), 520) // the picture takes the spare height
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                Panel("Cabinet", trailing: Chooser(label: "cabinet", options: cabs.map(Self.pretty), index: model.cab) { model.setCab($0) }.frame(width: 300)) {
                    CabinetScene(cab: cabs.indices.contains(model.cab) ? cabs[model.cab] : "", mics: [placed(0), placed(1)]).frame(height: scene)
                }
                Panel("Speaker") {
                    VStack(spacing: 18) {
                        Knob(model: model, label: "Thermal compression", keys: ["SLOT 1/effect_0/thermal", "SLOT 2/effect_0/thermal"], size: 60)
                        Knob(model: model, label: "Cone cry", keys: ["SLOT 1/effect_0/cone_cry_master_sensitivity", "SLOT 2/effect_0/cone_cry_master_sensitivity"], size: 60)
                    }.frame(height: scene)
                }.frame(width: 190)
            }
            HStack(alignment: .top, spacing: 16) {
                mic(0); mic(1)
                let sides = ["AUX 3/", "AUX 4/"], index = model.controls["AUX 3/effect_0/room_mic"]?.index ?? 0, shown = Art.room.indices.contains(index) ? Art.room[index] : Art.room[0]
                Panel("Room", trailing: LampButton(model: model, label: "Mute", keys: sides.map { $0 + "out/mute" })) {
                    VStack(spacing: 14) {
                        Chooser(label: "room mic", options: Self.roomMics, index: index) { model.choose(sides.map { $0 + "effect_0/room_mic" }, $0) }
                        HStack(spacing: 8) {
                            MicPortrait(id: shown.id, pair: shown.pair, muted: model.controls["AUX 3/out/mute"]?.isOn == true)
                            VStack(spacing: 12) {
                                Knobs(model: model, prefixes: sides, items: [("Volume", "out/gain"), ("Balance", "effect_0/room_balance")], size: 50, centered: ["effect_0/room_balance"])
                                HStack(spacing: 6) { LampButton(model: model, label: "Damping", keys: sides.map { $0 + "effect_0/room_damp" }); LampButton(model: model, label: "Low cut", keys: sides.map { $0 + "effect_0/room_hp" }) }
                            }
                        }
                    }
                }
            }
        }
    }

    private func mic(_ i: Int) -> some View {
        let p = "AUX \(i + 1)/"
        return Panel("Mic \(i + 1)", trailing: LampButton(model: model, label: "Mute", keys: [p + "out/mute"])) {
            VStack(spacing: 14) {
                Chooser(label: "mic \(i + 1)", options: options(p + "effect_0/mic").map(Self.pretty), index: model.mics[i]) { model.setMic(i, $0) }
                HStack(spacing: 8) {
                    MicPortrait(id: Art.mics.indices.contains(model.mics[i]) ? Art.mics[model.mics[i]] : "57", muted: model.controls[p + "out/mute"]?.isOn == true)
                    VStack(spacing: 12) {
                        Knobs(model: model, prefixes: [p], items: [("Volume", "out/gain"), ("Pan", "out/pan")], size: 50, centered: ["out/pan"])
                        HStack(spacing: 6) { LampButton(model: model, label: "Off axis", keys: [p + "effect_0/axis"], inverted: true); LampButton(model: model, label: "Low cut", keys: [p + "effect_0/hp"]) }
                    }
                }
            }
        }
    }
}

struct EQPage: View {
    @ObservedObject var model: OxModel
    private let bands = [("Bass", "lf"), ("Low Mid", "lmf"), ("Mid", "mf"), ("High Mid", "hmf"), ("Treble", "hf")]
    private func k(_ s: String) -> [String] { model.eqTarget.prefixes.map { $0 + s } }
    private func control(_ s: String) -> Control? { model.controls[k(s)[0]] }

    private var curve: EQCurve {
        let active: [EQCurve.Band] = bands.compactMap { _, id in
            guard control(id + "_enable")?.isOn == true, let f = amount(control(id + "_freq")?.text), let g = amount(control(id + "_gain")?.text) else { return nil }
            let shelf = control(id + "_shelf_enable")?.isOn == true && (id == "lf" || id == "hf")
            return .init(freq: f, gain: g, q: max(amount(control(id + "_q")?.text) ?? 1, 0.3), shelf: shelf ? (id == "lf" ? -1 : 1) : 0)
        }
        func cut(_ id: String) -> Double? { control(id + "_enable")?.isOn == true ? amount(control(id + "_freq")?.text) : nil }
        return EQCurve(bands: active, lowCut: cut("lc"), highCut: cut("hc"), enabled: control("master_enable")?.isOn == true)
    }

    var body: some View {
        VStack(spacing: 16) {
            Panel("Equalizer", trailing: LampButton(model: model, label: "EQ on", keys: k("master_enable"))) {
                VStack(spacing: 12) {
                    KeyRow(options: OxModel.EQTarget.allCases.map(\.rawValue), index: OxModel.EQTarget.allCases.firstIndex(of: model.eqTarget) ?? 0) { model.eqTarget = OxModel.EQTarget.allCases[$0] }
                    curve.frame(height: 116).help("Approximate curve, computed from the values below")
                }
            }
            HStack(alignment: .top, spacing: 10) {
                ForEach(bands, id: \.1) { name, id in
                    Panel(name, trailing: LampSwitch(model: model, label: name, keys: k(id + "_enable"))) {
                        VStack(spacing: 10) {
                            Knob(model: model, label: "Gain", keys: k(id + "_gain"), size: 50, centered: true)
                            Knob(model: model, label: "Frequency", keys: k(id + "_freq"), size: 40)
                            Knob(model: model, label: "Q", keys: k(id + "_q"), size: 40)
                        }
                    }
                }
                Panel("Cuts") {
                    VStack(spacing: 10) {
                        LampButton(model: model, label: "Low cut", keys: k("lc_enable"))
                        Knob(model: model, label: "Frequency", keys: k("lc_freq"), size: 40)
                        LampButton(model: model, label: "High cut", keys: k("hc_enable"))
                        Knob(model: model, label: "Frequency", keys: k("hc_freq"), size: 40)
                    }
                }
            }
        }
    }
}

/// Only the lamp, where there is no room for a caption.
struct LampSwitch: View {
    @ObservedObject var model: OxModel
    let label: String, keys: [String]
    var body: some View {
        if let c = model.controls[keys[0]] {
            Button { model.set(keys, c.isOn ? 0 : 1) } label: { Lamp(on: c.isOn, size: 10).padding(6).background(Key(pressed: c.isOn)) }
                .buttonStyle(.plain).help("\(label) on/off").accessibilityLabel(label).accessibilityValue(c.isOn ? "On" : "Off")
        }
    }
}

struct CompPage: View {
    @ObservedObject var model: OxModel
    var body: some View {
        let p = "MASTER/effect_1/"
        Panel("1176 Compressor") {
            VStack(spacing: 26) {
                HStack(alignment: .center, spacing: 10) {
                    Knob(model: model, label: "Input", keys: [p + "input"], size: 128).frame(maxWidth: .infinity)
                    Knob(model: model, label: "Output", keys: [p + "output"], size: 128).frame(maxWidth: .infinity)
                    VStack(spacing: 14) { Knob(model: model, label: "Attack", keys: [p + "attack"], size: 58); Knob(model: model, label: "Release", keys: [p + "release"], size: 58) }.frame(maxWidth: .infinity)
                }
                HStack(alignment: .top, spacing: 24) { Pick(model: model, label: "Ratio", keys: [p + "ratio"]); Pick(model: model, label: "Meter", keys: [p + "meter"]) }
            }.padding(.vertical, 10)
        }
    }
}

struct DelayPage: View {
    @ObservedObject var model: OxModel
    private let p = "MASTER/effect_2/"
    var body: some View {
        let on = model.controls[p + "power"]?.isOn == true
        VStack(spacing: 16) {
            Panel("Delay", trailing: LampButton(model: model, label: "On", keys: [p + "power"])) {
                VStack(spacing: 16) {
                    EchoArt(a: amount(model.controls[p + "delay_a"]?.text) ?? 0, b: amount(model.controls[p + "delay_b"]?.text) ?? 0, decay: amount(model.controls[p + "recirc"]?.text) ?? 0, on: on).frame(height: 96)
                    Pick(model: model, label: "Mode", keys: [p + "mode"])
                    Knobs(model: model, prefixes: [p], items: [("Time A", "delay_a"), ("Time B", "delay_b"), ("Feedback", "recirc"), ("Mix", "mix"), ("Level", "level")], size: 72, centered: ["level"])
                    HStack(spacing: 8) { LampButton(model: model, label: "Link A and B", keys: [p + "link"]); LampButton(model: model, label: "Sync to tempo", keys: [p + "sync"]) }
                }
            }
            Panel("Tone & Modulation") {
                VStack(spacing: 16) {
                    Knobs(model: model, prefixes: [p], items: [("High pass", "hi_pass"), ("Low pass", "lo_pass"), ("Pan A", "pan_a"), ("Pan B", "pan_b"), ("Rate", "rate"), ("Depth", "depth")], size: 52, centered: ["pan_a", "pan_b"])
                    Pick(model: model, label: "LFO", keys: [p + "lfo"])
                }
            }
        }
    }
}

struct ReverbPage: View {
    @ObservedObject var model: OxModel
    private let p = "MASTER/effect_3/"
    var body: some View {
        let on = model.controls[p + "power"]?.isOn == true
        VStack(spacing: 16) {
            Panel("Plate Reverb", trailing: LampButton(model: model, label: "On", keys: [p + "power"])) {
                VStack(spacing: 16) {
                    TailArt(pre: amount(model.controls[p + "pre_delay"]?.text) ?? 0, time: amount(model.controls[p + "reverb_time"]?.text) ?? 1, on: on).frame(height: 96)
                    Knobs(model: model, prefixes: [p], items: [("Mix", "mix"), ("Reverb time", "reverb_time"), ("Pre-delay", "pre_delay"), ("Bass", "bass"), ("Treble", "treble")], size: 72, centered: ["bass", "treble"])
                    Pick(model: model, label: "Plate", keys: [p + "plate_a_b_c"])
                }
            }
            Panel("Image & Modulation") {
                HStack(alignment: .top, spacing: 24) {
                    Knobs(model: model, prefixes: [p], items: [("Width", "width"), ("Balance", "balance"), ("Rate", "mod_rate"), ("Depth", "mod_depth")], size: 52, centered: ["balance"])
                    Pick(model: model, label: "Input filter", keys: [p + "input_filter"]).frame(width: 220).padding(.top, 14)
                }
            }
        }
    }
}
