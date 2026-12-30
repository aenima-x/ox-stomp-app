import SwiftUI

/// Save, Save As… and a menu for the active preset, next to its name.
struct SaveBar: View {
    @ObservedObject var model: OxModel
    var body: some View {
        HStack(spacing: 6) {
            if let p = model.userPreset {
                key("Save", lit: model.edited) { model.prompt = .replace(p) }.help("Replace “\(p.title)” with the current sound (⌘S)")
            }
            key("Save As…", lit: model.edited && model.userPreset == nil) { model.askSaveAs() }.help("Save the current sound as a new preset (⇧⌘S)")
            Menu {
                Button("New Preset") { model.askNew() }
                Button("Import from File…") { model.askImport() }
                Button("Export to File…") { PresetFile.export(model) }
                if let p = model.activePreset { Divider(); PresetActions(model: model, preset: p) }
            } label: { Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.dim).frame(width: 28, height: 24).background(Key(pressed: false)).contentShape(Rectangle()) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("Preset actions")
            if model.saving { ProgressView().controlSize(.small).padding(.leading, 4) }
        }
        .disabled(model.saving)
    }
    private func key(_ title: String, lit: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) { if lit { Lamp(on: true, size: 6) }; Text(title).font(Theme.label(11)).foregroundStyle(lit ? Theme.amber : Theme.cream).fixedSize() }
                .padding(.horizontal, 10).frame(height: 24).background(Key(pressed: false)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct PresetActions: View {
    @ObservedObject var model: OxModel
    let preset: Preset
    var body: some View {
        Menu("Assign to RIG Knob") {
            ForEach(model.rigKnob.indices, id: \.self) { i in
                Button { model.askAssign(preset, to: i) } label: { let t = "\(i + 1) · \(model.rigKnob[i].title)"; if model.rigKnob[i].id == preset.id { Label(t, systemImage: "checkmark") } else { Text(t) } }
            }
        }
        if preset.isUser { manage }
    }
    @ViewBuilder private var manage: some View {
        Divider()
        Button("Rename…") { model.askRename(preset) }
        Button("Delete…", role: .destructive) { model.prompt = .delete(preset) }.disabled(model.isOnKnob(preset))
        if model.isOnKnob(preset) { Text("On the RIG knob, so it can't be deleted") }
    }
}

/// The question asked before anything is written.
struct PromptSheet: View {
    @ObservedObject var model: OxModel
    let prompt: OxModel.Prompt
    @FocusState private var typing: Bool

    private var title: String {
        switch prompt {
        case .saveAs: return "Save as New Preset"
        case .rename: return "Rename Preset"
        case .replace(let p): return "Replace “\(p.title)”?"
        case .delete(let p): return "Delete “\(p.title)”?"
        case .new: return "Start a new preset?"
        case .importFile: return "Import a preset?"
        case .assign(let p, let i): return "Assign “\(p.title)” to position \(i + 1)?"
        }
    }
    private var detail: String {
        let blip = model.bypassed ? " The pedal turns on for a moment while saving." : ""
        switch prompt {
        case .saveAs: return "It's stored on the pedal, under Your Presets." + blip
        case .rename: return "Its sound stays the same."
        case .replace: return "The saved sound is replaced by the current one. This can't be undone." + blip
        case .delete: return "It's erased from the pedal. This can't be undone."
        case .new: return "A neutral sound replaces the current one, and the changes you haven't saved would be lost."
        case .importFile: return "The sound in the file replaces the current one, and the changes you haven't saved would be lost."
        case .assign: return "The pedal may load it at once, and the changes you haven't saved would be lost."
        }
    }
    private var named: Bool { switch prompt { case .saveAs, .rename: return true; default: return false } }
    private var verb: String { switch prompt { case .saveAs: return "Save"; case .rename: return "Rename"; case .replace: return "Replace"; case .delete: return "Delete"; case .assign: return "Assign"; case .importFile: return "Choose File…"; case .new: return "Start" } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: 17, weight: .bold, design: .rounded)).foregroundStyle(Theme.cream).lineLimit(2)
            Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            if named {
                TextField("Name", text: $model.draftName).textFieldStyle(.plain).font(.system(size: 14)).foregroundStyle(Theme.cream).focused($typing).onSubmit(confirm)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Theme.well).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.amber.opacity(0.4))))
                Text(model.nameProblem ?? " ").font(.system(size: 11.5)).foregroundStyle(Theme.amber)
            }
            HStack(spacing: 10) {
                Spacer()
                Button("Cancel", role: .cancel) { model.prompt = nil }.keyboardShortcut(.cancelAction)
                // Replacing and deleting need a click: Return doesn't confirm them.
                if named { Button(verb, action: confirm).keyboardShortcut(.defaultAction).disabled(model.nameProblem != nil) }
                else { Button(verb, role: .destructive, action: confirm) }
            }.controlSize(.large)
        }
        .padding(22).frame(width: 400)
        .background(Theme.background).tint(Theme.amber).preferredColorScheme(.dark)
        .onAppear { typing = named }
    }

    private func confirm() {
        guard !named || model.nameProblem == nil else { return }
        let name = model.draftName
        model.prompt = nil
        Task {
            switch prompt {
            case .saveAs: await model.saveAs(name)
            case .rename(let p): await model.rename(p, to: name)
            case .replace(let p): await model.replace(p)
            case .delete(let p): await model.delete(p)
            case .assign(let p, let i): await model.assign(p, to: i)
            case .importFile: PresetFile.open(model)
            case .new: await model.newPreset()
            }
        }
    }
}
