import AppKit
import SwiftUI

@main
struct OxStompApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    @StateObject private var model = OxModel()
    private var ready: Bool { model.status == .connected && !model.saving && model.prompt == nil }
    var body: some Scene {
        Window("OX Stomp", id: "main") {
            ContentView(model: model).onAppear { delegate.model = model; delegate.snapshots(of: model) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 830)
        .commands {
            CommandGroup(replacing: .sidebar) {
                Button(model.showsPresets ? "Hide Presets" : "Show Presets") { PresetToggle.toggle(model) }.keyboardShortcut("s", modifiers: [.control, .command])
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save") { if let p = model.userPreset { model.prompt = .replace(p) } else { model.askSaveAs() } }.keyboardShortcut("s").disabled(!ready)
                Button("Save As…") { model.askSaveAs() }.keyboardShortcut("s", modifiers: [.command, .shift]).disabled(!ready)
            }
        }
    }
}

@MainActor
final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        setbuf(stdout, nil)
        if let file = ProcessInfo.processInfo.environment["OX_ICON"] { AppIcon.write(to: file); exit(0) }
        NSApp.setActivationPolicy(.regular); NSApp.activate() }
    weak var model: OxModel?
    private var leaving = false
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        guard let model, !leaving else { return .terminateNow }
        leaving = true
        Task { await model.shutdown(); app.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }

    /// Developer aid: OX_SNAPSHOT=<folder> saves a picture of every tab and quits.
    /// With OX_SELFTEST=<runs> it also exercises the controls on the pedal and restores them.
    func snapshots(of model: OxModel) {
        let env = ProcessInfo.processInfo.environment, folder = env["OX_SNAPSHOT"]
        guard folder != nil || env["OX_SELFTEST"] != nil else { return }
        Task {
            for _ in 0..<80 where model.status != .connected { try? await Task.sleep(for: .milliseconds(100)) }
            for (i, tab) in OxModel.Tab.allCases.enumerated() where folder != nil {
                model.tab = tab
                try? await Task.sleep(for: .milliseconds(350))
                guard let v = NSApp.windows.first(where: \.isVisible)?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder ?? "")/tab\(i).png"))
            }
            if env["OX_DEMO"] != nil, let folder { await demoChecks(model, folder) }
            for run in 0..<(Int(ProcessInfo.processInfo.environment["OX_SELFTEST"] ?? "") ?? 0) {
                let start = Date(), lines = await model.selfTest(), bad = lines.filter { $0.hasPrefix("FAIL") }
                print("run \(run + 1): \(bad.count) failures, \(Int(Date().timeIntervalSince(start)))s")
                (run == 0 ? lines : lines.filter { !$0.hasPrefix("OK") }).forEach { print("  ", $0) }
            }
            print("status \(model.status) controls \(model.controls.count) banks \(model.banks.count) presets \(model.banks.flatMap(\.presets).count) current '\(model.currentPresetName)' notice \(model.notice ?? "-")")
            // From the run loop, as a menu command would: quitting inside this task would block the goodbye.
            NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
        }
    }
}

extension Delegate {
    /// With OX_DEMO: pictures of several cabinets, and a real mouse drag on the Output knob.
    private func demoChecks(_ model: OxModel, _ folder: String) async {
        guard let window = NSApp.windows.first(where: \.isVisible), let v = window.contentView else { return }
        model.tab = .cab
        if let p = model.banks.first(where: { $0.id == Bank.user })?.presets.first {
            for (name, prompt) in [("saveas", OxModel.Prompt.saveAs), ("replace", .replace(p)), ("rename", .rename(p)), ("delete", .delete(p))] {
                model.draftName = p.title; model.prompt = prompt
                try? await Task.sleep(for: .milliseconds(700))
                if let s = window.attachedSheet?.contentView, let rep = s.bitmapImageRepForCachingDisplay(in: s.bounds) {
                    s.cacheDisplay(in: s.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/ask-\(name).png"))
                }
                model.prompt = nil
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        for i in [0, 4, 7, 12, 16, 21] {
            model.setCab(i); model.setMic(0, i % 6); model.setMic(1, (i + 3) % 6)
            try? await Task.sleep(for: .milliseconds(200))
            let area = NSRect(x: 236, y: v.isFlipped ? 140 : v.bounds.height - 540, width: 690, height: 400)
            guard let rep = v.bitmapImageRepForCachingDisplay(in: area) else { continue }
            v.cacheDisplay(in: area, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/cab\(i).png"))
        }
        // Mouse events go through the app's own queue, like real ones.
        func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ n: Int) async {
            if let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: v.bounds.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: n, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) { NSApp.postEvent(e, atStart: false) }
            try? await Task.sleep(for: .milliseconds(30))
        }
        // One button beside the search field hides the presets, another beside the title shows them again.
        func picture(_ name: String) {
            guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
        let shown0 = model.showsPresets, frame0 = window.frame
        await send(.leftMouseDown, 214, 52, 3); await send(.leftMouseUp, 214, 52, 3)
        try? await Task.sleep(for: .milliseconds(500))
        let hidden = !model.showsPresets
        picture("hidden")
        window.setFrame(NSRect(x: frame0.minX, y: frame0.minY, width: 100, height: frame0.height), display: true)
        try? await Task.sleep(for: .milliseconds(300))
        let narrow = window.frame.width
        picture("hidden-narrow")
        await send(.leftMouseDown, 34, 62, 4); await send(.leftMouseUp, 34, 62, 4)
        try? await Task.sleep(for: .milliseconds(500))
        picture("shown-again")
        print("presets shown \(shown0) -> hidden \(hidden) -> shown \(model.showsPresets); window width \(frame0.width), narrowest hidden \(narrow), after showing \(window.frame.width)")
        window.setFrame(frame0, display: true); try? await Task.sleep(for: .milliseconds(300))
        let right = v.bounds.width, was = model.bypassed
        await send(.leftMouseDown, right - 56, 64, 1); await send(.leftMouseUp, right - 56, 64, 1)
        try? await Task.sleep(for: .milliseconds(150))
        print("click on the footswitch: \(was) -> \(model.bypassed); key window \(window.isKeyWindow), active \(NSApp.isActive)")
        func level() -> Double { model.controls["MASTER/out/gain"]?.normalized ?? -1 }
        let before = level()
        await send(.leftMouseDown, right - 140, 64, 2)
        for i in 1...10 { await send(.leftMouseDragged, right - 140, 64 + CGFloat(4 * i), 2) }
        await send(.leftMouseUp, right - 140, 104, 2)
        try? await Task.sleep(for: .milliseconds(150))
        print("knob dragged 40 points down: \(before) -> \(level())")
    }
}

/// The app icon is drawn too: OX_ICON=<file.png> writes it (see build.sh).
@MainActor
struct AppIcon: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185).fill(LinearGradient(colors: [Color(red: 0.27, green: 0.235, blue: 0.21), Color(red: 0.09, green: 0.08, blue: 0.075)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 185).strokeBorder(.white.opacity(0.14), lineWidth: 6))
            Circle().fill(RadialGradient(colors: [Color(white: 0.08), Color(white: 0.27), Color(white: 0.1)], center: .center, startRadius: 90, endRadius: 330)).frame(width: 650)
            ForEach(0..<4, id: \.self) { i in Circle().stroke(.black.opacity(0.5), lineWidth: 8).frame(width: CGFloat(590 - i * 62)) }
            Circle().trim(from: 0, to: 0.56).stroke(Theme.amber, style: .init(lineWidth: 30, lineCap: .round)).rotationEffect(.degrees(135)).frame(width: 690).shadow(color: Theme.amber.opacity(0.8), radius: 26)
            Circle().fill(RadialGradient(colors: [Theme.amber, Color(red: 0.62, green: 0.31, blue: 0.08)], center: UnitPoint(x: 0.4, y: 0.33), startRadius: 6, endRadius: 150)).frame(width: 220).shadow(color: .black.opacity(0.7), radius: 18, y: 10)
        }
        .frame(width: 824, height: 824).clipShape(RoundedRectangle(cornerRadius: 185)).padding(100)
    }
    static func write(to file: String) {
        let renderer = ImageRenderer(content: AppIcon())
        guard let image = renderer.cgImage else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
    }
}
