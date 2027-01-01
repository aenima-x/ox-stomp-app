import SwiftUI

struct ContentView: View {
    /// The least it needs with the presets showing.
    static let width: CGFloat = 1100, height: CGFloat = 812
    @ObservedObject var model: OxModel

    var body: some View {
        Group {
            switch model.status {
            case .connected:
                HStack(spacing: 0) {
                    if model.showsPresets { PresetList(model: model).frame(width: PresetList.width).transition(.move(edge: .leading)) }
                    VStack(spacing: 0) {
                        Header(model: model)
                        GeometryReader { g in VStack(spacing: 0) {
                            Editor(model: model)
                            Desk(model: model, height: Desk.height(in: g.size))
                        } }
                    }
                }
                .clipped()
            case .loading: Waiting(title: "Reading the pedal…", detail: "This takes a couple of seconds.", busy: true)
            case .searching: Waiting(title: "Connect your OX Stomp", detail: "Power it on and connect it to your Mac with a USB-C data cable.", busy: true)
            case .failed(let why): Waiting(title: "Couldn't Connect", detail: why + " Retrying…", busy: false)
            }
        }
        .frame(minWidth: Self.width - (model.showsPresets ? 0 : PresetList.width), minHeight: Self.height)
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
            Logo(color: Theme.cream, width: 220).padding(.bottom, 10)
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
                    Text(model.isNew ? model.imported : model.currentPresetName.isEmpty ? "No Preset" : model.currentPresetName).font(.system(size: 25, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                    HStack(spacing: 6) { Lamp(on: true, size: 6); Text(model.isNew ? "Not saved yet" : model.imported.isEmpty ? "OX Stomp connected · firmware \(model.firmware)" : "“\(model.imported)” imported, not saved yet").font(.system(size: 11)).foregroundStyle(Theme.dim) }
                }
                Spacer(minLength: 0)
                SaveBar(model: model)
            }
            .padding(.horizontal, 20).padding(.top, 25).padding(.bottom, 3)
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

/// The part that changes with the tab. It fills the space above the desk, and scrolls only if there is too little.
struct Editor: View {
    @ObservedObject var model: OxModel
    var body: some View {
        GeometryReader { g in ScrollView {
            Group {
                switch model.tab {
                case .cab: CabPage(model: model)
                case .eq: EQPage(model: model)
                case .comp: CompPage(model: model)
                case .delay: DelayPage(model: model)
                case .reverb: ReverbPage(model: model)
                case .pedal: FootswitchPage(model: model)
                }
            }.frame(height: max(g.size.height - 28, 370)).padding(.horizontal, 18).padding(.vertical, 14)
        } }
    }
}

// MARK: Pages

struct CabPage: View {
    @ObservedObject var model: OxModel
    private func placed(_ i: Int) -> CabinetScene.Mic {
        let p = "AUX \(i + 1)/"
        return .init(index: model.mics[i], offAxis: model.controls[p + "effect_0/axis"]?.isOn == false, muted: model.controls[p + "out/mute"]?.isOn == true)
    }

    var body: some View {
        let cabs = model.controls["AUX 1/effect_0/cab"]?.options ?? [], gear = cabs.indices.contains(model.cab) ? Gear.cabs[cabs[model.cab]] : nil
        HStack(spacing: 14) {
            Panel("Cabinet", trailing: HStack(spacing: 8) {
                if let gear {
                    Info(name: "About the cabinet", note: gear.note) { Image(systemName: "info.circle").font(.system(size: 14, weight: .semibold)).foregroundStyle($0 ? Theme.amber : Theme.dim).frame(width: 22, height: 28) }
                }
                Chooser(label: "cabinet", options: cabs.map(Gear.cab), index: model.cab) { model.setCab($0) }.frame(width: 390).help(gear.map { "\($0.about). Universal Audio’s name: \($0.original)" } ?? "")
            }) {
                CabinetScene(cab: cabs.indices.contains(model.cab) ? cabs[model.cab] : "", mics: [placed(0), placed(1)], rug: model.controls["AUX 3/effect_0/room_damp"]?.isOn == true).frame(maxHeight: .infinity)
            }
            // Narrow, to leave the room to the picture.
            Panel("Speaker") {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Knob(model: model, label: "Thermal", keys: ["SLOT 1/effect_0/thermal", "SLOT 2/effect_0/thermal"], size: 44, name: "Thermal compression")
                    Spacer(minLength: 0)
                    Knob(model: model, label: "Cone cry", keys: ["SLOT 1/effect_0/cone_cry_master_sensitivity", "SLOT 2/effect_0/cone_cry_master_sensitivity"], size: 44)
                    Spacer(minLength: 0)
                }.frame(maxHeight: .infinity)
            }.frame(width: 102)
        }
    }
}

private final class Shown: ObservableObject { @Published var on = false }

/// A button that tells what Universal Audio calls a cabinet or a microphone, and how it sounds. Its label knows whether the card is open.
struct Info<Label: View>: View {
    let name: String, note: Gear.Note
    var edge = Edge.bottom
    @ViewBuilder let label: (Bool) -> Label
    @StateObject private var shown = Shown()
    var body: some View {
        Button { shown.on.toggle() } label: { label(shown.on).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(name).help("\(note.about). Universal Audio’s name: \(note.original)")
            .popover(isPresented: $shown.on, arrowEdge: edge) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("UNIVERSAL AUDIO’S NAME").font(Theme.label(10)).tracking(1.2).foregroundStyle(Theme.dim)
                    Text(note.original).font(.system(size: 17, weight: .bold, design: .rounded)).foregroundStyle(Theme.amber).textSelection(.enabled)
                    Text(note.about).font(.system(size: 12)).foregroundStyle(Theme.cream).fixedSize(horizontal: false, vertical: true)
                    Text(note.sound).font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                }.frame(width: 250, alignment: .leading).padding(14)
                .background { Color(red: 0.165, green: 0.15, blue: 0.137).padding(-30) } // its arrow too, whatever the system's appearance
            }
    }
}

struct EQPage: View {
    @ObservedObject var model: OxModel
    private let bands = [("Bass", "lf"), ("Low Mid", "lmf"), ("Mid", "mf"), ("High Mid", "hmf"), ("Treble", "hf")]
    private func k(_ s: String) -> [String] { model.eqTarget.prefixes.map { $0 + s } }

    var body: some View {
        let targets = OxModel.EQTarget.allCases
        Panel("\(model.eqTarget.rawValue) Equalizer", trailing: HStack(spacing: 14) {
            KeyRow(options: targets.map(\.rawValue), index: targets.firstIndex(of: model.eqTarget) ?? 0) { model.eqTarget = targets[$0] }.frame(width: 270)
            LampButton(model: model, label: "EQ on", keys: k("master_enable"))
        }) {
            VStack(spacing: 12) {
                EQGraph(model: model, prefixes: model.eqTarget.prefixes).id(model.eqTarget).frame(minHeight: 84, maxHeight: .infinity)
                HStack(alignment: .top, spacing: 0) {
                    ForEach(bands, id: \.1) { name, id in
                        column(name) { LampSwitch(model: model, label: name, keys: k(id + "_enable")) } knobs: {
                            HStack(spacing: 0) {
                                Knob(model: model, label: "Freq", keys: k(id + "_freq"), size: 26, name: name + " frequency").frame(maxWidth: .infinity)
                                Knob(model: model, label: "Gain", keys: k(id + "_gain"), size: 26, centered: true, name: name + " gain").frame(maxWidth: .infinity)
                                Knob(model: model, label: "Q", keys: k(id + "_q"), size: 26, name: name + " Q").frame(maxWidth: .infinity)
                            }
                        }
                        Rectangle().fill(.white.opacity(0.07)).frame(width: 1)
                    }
                    HStack(alignment: .top, spacing: 0) {
                        ForEach([("Low", "lc"), ("High", "hc")], id: \.1) { name, id in
                            column(name) { LampSwitch(model: model, label: name + " cut", keys: k(id + "_enable")) } knobs: { Knob(model: model, label: "Cut", keys: k(id + "_freq"), size: 26, name: name + " cut frequency") }
                        }
                    }.frame(maxWidth: .infinity)
                }.fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func column(_ title: String, @ViewBuilder lamp: () -> some View, @ViewBuilder knobs: () -> some View) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 2) { Text(title.uppercased()).font(Theme.label(10)).tracking(0.6).foregroundStyle(Theme.cream).lineLimit(1).minimumScaleFactor(0.7); Spacer(minLength: 0); lamp() }.frame(height: 22)
            knobs()
        }.padding(.horizontal, 4).frame(maxWidth: .infinity)
    }
}

/// Only the lamp, where there is no room for a caption.
struct LampSwitch: View {
    @ObservedObject var model: OxModel
    let label: String, keys: [String]
    var body: some View {
        if let c = model.controls[keys[0]] {
            Button { model.set(keys, c.isOn ? 0 : 1) } label: { Lamp(on: c.isOn, size: 10, color: Theme.red).padding(6).background(Key(pressed: c.isOn, edge: Theme.red)) }
                .buttonStyle(.plain).help("\(label) on/off").accessibilityLabel(label).accessibilityValue(c.isOn ? "On" : "Off")
        }
    }
}
