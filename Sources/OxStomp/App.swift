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
                // Twice the window's size, sharp enough for the README's screenshots.
                guard let v = NSApp.windows.first(where: \.isVisible)?.contentView,
                      let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width) * 2, pixelsHigh: Int(v.bounds.height) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
                rep.size = v.bounds.size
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
        let part = ProcessInfo.processInfo.environment["OX_PART"] // "pictures" or "clicks" runs half of this, so both can run at once
        model.tab = .cab
        if part != "clicks", let p = model.banks.first(where: { $0.id == Bank.user })?.presets.first {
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
        for i in 0..<22 where part != "clicks" {
            model.setCab(i); model.setMic(0, i % 7); model.setMic(1, (i + 3) % 7)
            for (key, on) in [("AUX 1/effect_0/axis", i % 2 == 0), ("AUX 2/effect_0/axis", i % 3 == 0), ("AUX 2/out/mute", i % 5 == 4)] where model.controls[key]?.isOn != on { model.set([key], on ? 1 : 0) }
            try? await Task.sleep(for: .milliseconds(200))
            let area = NSRect(x: 236, y: v.isFlipped ? 140 : v.bounds.height - 540, width: 690, height: 400)
            guard let rep = v.bitmapImageRepForCachingDisplay(in: area) else { continue }
            v.cacheDisplay(in: area, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/cab\(i).png"))
        }
        if part == "pictures" { return }
        // Mouse events go through the app's own queue, like real ones.
        func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ n: Int) async {
            if let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: v.bounds.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: n, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) { NSApp.postEvent(e, atStart: false) }
            try? await Task.sleep(for: .milliseconds(30))
        }
        func picture(_ name: String) {
            guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
        // Selectors: the arrows step, and the menu opens from anywhere between them, not only on the text.
        var opened = 0
        let watch = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { n in
            opened += 1
            let menu = n.object as? NSMenu
            RunLoop.main.perform(inModes: [.eventTracking, .common]) { menu?.cancelTracking() }
        }
        func click(_ x: CGFloat, _ y: CGFloat, _ n: Int) async {
            await send(.leftMouseDown, x, y, n); await send(.leftMouseUp, x, y, n)
            try? await Task.sleep(for: .milliseconds(350))
        }
        // Left and right ends of each selector in the 1120 point wide window; the last row is the cabinet's in larger ones.
        let start = window.frame
        for (name, y, left, right, grow) in [("cabinet", 196.0, 490.0, 880.0, 0.0), ("mic 1", 600, 270, 510, 0), ("mic 2", 600, 558, 798, 0), ("room", 600, 846, 1086, 0), ("cabinet, wider", 196, 610, 1000, 120), ("cabinet, larger", 196, 790, 1180, 300)] as [(String, CGFloat, CGFloat, CGFloat, CGFloat)] {
            if grow > 0 { window.setFrame(NSRect(x: start.minX, y: start.minY, width: start.width + grow, height: start.height + (grow > 200 ? 100 : 0)), display: true); try? await Task.sleep(for: .milliseconds(300)); picture("selector\(Int(grow))") }
            func value() -> Int { name.hasPrefix("cabinet") ? model.cab : name == "room" ? model.controls["AUX 3/effect_0/room_mic"]?.index ?? -1 : model.mics[name == "mic 1" ? 0 : 1] }
            let a = value(); await click(right - 12, y, 20); let b = value(); await click(left + 12, y, 21); let c = value()
            var hits: [String] = []
            for (spot, x, dy) in [("left", left + 30, 0.0), ("text", (left + right) / 2, 0), ("right", right - 30, 0), ("top", right - 40, -10), ("bottom", left + 40, 10)] as [(String, CGFloat, CGFloat)] {
                let was = opened; await click(x, y + dy, 22); if opened > was { hits.append(spot) }
            }
            print("selector \(name): arrows \(a) -> \(b) -> \(c); menu opens at \(hits)")
        }
        NotificationCenter.default.removeObserver(watch)
        window.setFrame(start, display: true); try? await Task.sleep(for: .milliseconds(300))
        // One button beside the search field hides the presets, another beside the title shows them again.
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
    private let gold = Color(red: 0.85, green: 0.72, blue: 0.45)
    private func fade(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> LinearGradient {
        LinearGradient(colors: [Color(red: a.0, green: a.1, blue: a.2), Color(red: b.0, green: b.1, blue: b.2)], startPoint: .top, endPoint: .bottom)
    }
    private func word(_ s: String, _ size: CGFloat) -> Text { Text(s).font(.system(size: size, weight: .black).width(.expanded)) }

    /// An amplifier's front: dark covering, grille cloth with gold piping, and a name plate.
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185).fill(fade((0.20, 0.18, 0.17), (0.08, 0.07, 0.07)))
            cloth.frame(width: 700, height: 700).clipShape(RoundedRectangle(cornerRadius: 120)).overlay(RoundedRectangle(cornerRadius: 120).strokeBorder(gold, lineWidth: 12))
            VStack(spacing: -30) { word("OX", 300); word("STOMP", 122).tracking(6) }
                .foregroundStyle(fade((1, 0.95, 0.80), (0.86, 0.66, 0.32))).padding(.horizontal, 40).padding(.top, 2).padding(.bottom, 34)
                .background(RoundedRectangle(cornerRadius: 46).fill(fade((0.16, 0.14, 0.13), (0.05, 0.05, 0.05))).overlay(RoundedRectangle(cornerRadius: 46).strokeBorder(gold, lineWidth: 9)).shadow(color: .black.opacity(0.7), radius: 18, y: 14))
        }
        .frame(width: 824, height: 824).clipShape(RoundedRectangle(cornerRadius: 185))
        .overlay(RoundedRectangle(cornerRadius: 185).strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 6))
        .shadow(color: .black.opacity(0.35), radius: 16, y: 10).padding(100)
    }
    private var cloth: some View {
        ZStack {
            Rectangle().fill(fade((0.72, 0.60, 0.40), (0.50, 0.39, 0.24)))
            Canvas { g, size in
                for x in stride(from: -size.height, to: size.width, by: 22) {
                    var down = Path(), up = Path()
                    down.move(to: CGPoint(x: x, y: 0)); down.addLine(to: CGPoint(x: x + size.height, y: size.height))
                    up.move(to: CGPoint(x: x + size.height, y: 0)); up.addLine(to: CGPoint(x: x, y: size.height))
                    g.stroke(down, with: .color(.black.opacity(0.22)), lineWidth: 7); g.stroke(up, with: .color(.white.opacity(0.13)), lineWidth: 5)
                }
            }
            Circle().fill(RadialGradient(colors: [.black.opacity(0.5), .black.opacity(0.28), .clear], center: .center, startRadius: 100, endRadius: 330))
        }
    }
    static func write(to file: String) {
        let renderer = ImageRenderer(content: AppIcon())
        guard let image = renderer.cgImage else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
    }
}
