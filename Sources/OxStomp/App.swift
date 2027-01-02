import AppKit
import SwiftUI

@main
struct OxStompApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    @StateObject private var model = OxModel()
    @StateObject private var updates = Updates.shared
    private var ready: Bool { model.status == .connected && !model.saving && model.prompt == nil }
    var body: some Scene {
        Window("OX Stomp", id: "main") {
            ContentView(model: model).onAppear { delegate.model = model; delegate.snapshots(of: model) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 830)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updates.ask() }
                Toggle("Check for Updates Automatically", isOn: Binding(get: { updates.automatic }, set: { updates.setAutomatic($0) }))
            }
            CommandGroup(replacing: .sidebar) {
                Button(model.showsPresets ? "Hide Presets" : "Show Presets") { PresetToggle.toggle(model) }.keyboardShortcut("s", modifiers: [.control, .command])
            }
            CommandGroup(replacing: .newItem) {
                Button("New Preset") { model.askNew() }.keyboardShortcut("n").disabled(!ready)
            }
            CommandGroup(replacing: .importExport) {
                Button("Import from File…") { model.askImport() }.disabled(!ready)
                Button("Export to File…") { PresetFile.export(model) }.disabled(!ready)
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
        NSApp.setActivationPolicy(.regular); NSApp.activate(); Updates.shared.start() }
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
    /// With OX_SELFTEST=<runs> it also exercises the controls on the pedal and restores them; =pans only the delay's pans.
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
            if env["OX_SELFTEST"] == "depth" { await model.depthTest { print($1 ? "OK  " : "FAIL", $0) } }
            if env["OX_SELFTEST"] == "typed" { await model.typedTest("desktop/src/check/measured.json") { print($1 ? "OK  " : "FAIL", $0) } }
            if env["OX_SELFTEST"] == "pans" { await model.panTest { print($1 ? "OK  " : "FAIL", $0) } }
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
    /// With OX_DEMO: pictures of several cabinets, and real mouse clicks and drags on the selectors and the desk.
    private func demoChecks(_ model: OxModel, _ folder: String) async {
        guard let window = NSApp.windows.first(where: \.isVisible), let v = window.contentView else { return }
        let part = ProcessInfo.processInfo.environment["OX_PART"] // "pictures" or "clicks" runs half of this, so both can run at once
        model.tab = .cab
        if part != "clicks", let p = model.banks.first(where: { $0.id == Bank.user })?.presets.first {
            for (name, prompt) in [("saveas", OxModel.Prompt.saveAs), ("replace", .replace(p)), ("rename", .rename(p)), ("delete", .delete(p)), ("import", .importFile)] {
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
            for (key, on) in [("AUX 1/effect_0/axis", i % 2 == 0), ("AUX 2/effect_0/axis", i % 3 == 0), ("AUX 2/out/mute", i % 5 == 4), ("AUX 3/effect_0/room_damp", i % 4 != 3)] where model.controls[key]?.isOn != on { model.set([key], on ? 1 : 0) }
            try? await Task.sleep(for: .milliseconds(400)) // the rug fades in
            let area = NSRect(x: 236, y: v.isFlipped ? 105 : v.bounds.height - 535, width: 770, height: 430)
            guard let rep = v.bitmapImageRepForCachingDisplay(in: area) else { continue }
            v.cacheDisplay(in: area, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/cab\(i).png"))
        }
        if part != "clicks" { // the starting screen, which the demo skips
            for (name, busy) in [("start-loading", true), ("start-failed", false)] {
                let host = NSHostingView(rootView: Waiting(title: busy ? "Reading the pedal…" : "Couldn't Connect", detail: busy ? "This takes a couple of seconds." : "The port is in use by another app. Retrying…", busy: busy)
                    .foregroundStyle(Theme.cream).background(Theme.background).environment(\.colorScheme, .dark))
                host.frame = NSRect(x: 0, y: 0, width: 960, height: 760); host.layoutSubtreeIfNeeded()
                try? await Task.sleep(for: .milliseconds(200))
                guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
            }
        }
        if part != "clicks" { // the footswitch modes don't all need the same room
            let mode = model.footswitchMode
            model.tab = .pedal
            for i in FootswitchMode.pedalOrder.indices {
                model.setFootswitchMode(i); try? await Task.sleep(for: .milliseconds(200))
                guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/mode\(i).png"))
            }
            model.setFootswitchMode(mode); model.tab = .cab
        }
        if part == "pictures" { return }
        // Mouse events go through the app's own queue, like real ones.
        func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ n: Int, clicks: Int = 1) async {
            if let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: v.bounds.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: n, clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1) { NSApp.postEvent(e, atStart: false) }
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
        // A place on the desk, from its left end and its bottom, in the desk's own design size.
        func desk(_ x: CGFloat, _ up: CGFloat) -> CGPoint {
            let left = model.showsPresets ? PresetList.width : 0, size = v.bounds.size, tall = Desk.height(in: CGSize(width: size.width - left, height: size.height - 108)), k = tall / Desk.full.height
            return CGPoint(x: left + (size.width - left - Desk.full.width * k) / 2 + x * k, y: size.height - up * k)
        }
        func strip(_ i: Int, _ x: CGFloat, _ up: CGFloat) -> CGPoint { desk(Desk.side + Desk.strip * CGFloat(i) + x, up) }
        let rows = (0..<3).map { (strip($0, 10, 307), strip($0, 228, 307)) }
        let right = v.bounds.width
        if part != "units" { // the cards about the cabinet and the microphones: one click shows each, and another one hides it
            func card() -> NSWindow? { NSApp.windows.first { $0.isVisible && String(describing: type(of: $0)).contains("Popover") } }
            for (n, (name, at)) in [("cabinet", CGPoint(x: right - 559, y: 150)), ("mic 1", strip(0, 33, 165)), ("mic 2", strip(1, 33, 165)), ("room mic", strip(2, 33, 165))].enumerated() {
                await click(at.x, at.y, 20 + 2 * n); let shown = card()
                if let c = shown?.contentView, let rep = c.bitmapImageRepForCachingDisplay(in: c.bounds) { c.cacheDisplay(in: c.bounds, to: rep); try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/about-\(name).png")) }
                if n == 1 { picture("about-window") }
                await click(at.x, at.y, 21 + 2 * n); try? await Task.sleep(for: .milliseconds(400))
                print("key about \(name): \(shown != nil && card() == nil ? "right" : "WRONG (shown \(shown != nil), hidden \(card() == nil))")")
            }
        }
        if part != "units" { // the notice of a new version: its cross hides it
            let wrong = Updates.selfCheck(); Updates.shared.pretend("99.10.0"); try? await Task.sleep(for: .milliseconds(200)); picture("update")
            let shown = Updates.shared.available; await click(right - 152, 48, 29); picture("update-dismissed")
            print("key update: \(shown ?? "-") -> \(Updates.shared.available ?? "-"); \(wrong.isEmpty && shown == "99.10.0" && Updates.shared.available == nil ? "right" : "WRONG \(wrong)")")
        }
        func level(_ out: String) -> Double { model.controls[out + "gain"]?.normalized ?? -1 }
        func drag(_ x: CGFloat, _ y: CGFloat) async {
            await send(.leftMouseDown, x, y, 2)
            for k in 1...10 { await send(.leftMouseDragged, x, y + CGFloat(4 * k), 2) }
            await send(.leftMouseUp, x, y + 40, 2)
            try? await Task.sleep(for: .milliseconds(150))
        }
        if part != "units" {
        // Left and right ends of each selector in the 1120 point wide window; the last row is the cabinet's in larger ones.
        let start = window.frame
        for (name, y, left, right, grow) in [("cabinet", 150.0, 581.0, 970.0, 0.0), ("mic 1", rows[0].0.y, rows[0].0.x, rows[0].1.x, 0), ("mic 2", rows[1].0.y, rows[1].0.x, rows[1].1.x, 0), ("room", rows[2].0.y, rows[2].0.x, rows[2].1.x, 0), ("cabinet, wider", 150, 701, 1090, 120), ("cabinet, larger", 150, 881, 1270, 300)] as [(String, CGFloat, CGFloat, CGFloat, CGFloat)] {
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
        await send(.leftMouseDown, 34, 48, 4); await send(.leftMouseUp, 34, 48, 4)
        try? await Task.sleep(for: .milliseconds(500))
        picture("shown-again")
        print("presets shown \(shown0) -> hidden \(hidden) -> shown \(model.showsPresets); window width \(frame0.width), narrowest hidden \(narrow), after showing \(window.frame.width)")
        window.setFrame(frame0, display: true); try? await Task.sleep(for: .milliseconds(300))
        // The desk is the same on every tab, so each one tries a different fader and mute.
        let strips: [(name: String, out: String)] = [("mic 1", "AUX 1/out/"), ("mic 2", "AUX 2/out/"), ("room", "AUX 3/out/"), ("master", "MASTER/out/")]
        for (i, tab) in OxModel.Tab.allCases.enumerated() {
            let n = i % strips.count, s = strips[n], cap = strip(n, n == 3 ? 54 : 104, 170), mute = strip(n, 155, 66)
            func muted() -> Bool? { model.controls[s.out + "mute"]?.isOn }
            model.tab = tab; try? await Task.sleep(for: .milliseconds(250))
            let l0 = level(s.out), m0 = muted()
            await drag(cap.x, cap.y)
            if n < 3 { await click(mute.x, mute.y, 5) }
            if i < 4 { picture("desk\(i)") }
            print("desk on \(tab.rawValue): \(s.name) fader dragged 40 points down \(l0) -> \(level(s.out))\(s.name == "room" ? ", other side \(level("AUX 4/out/") == level(s.out))" : "")" + (n < 3 ? "; mute \(m0 ?? false) -> \(muted() ?? false)" : ""))
        }
        // The other two switches of each strip.
        for (n, x, up, name, key) in [(0, 155.0, 112.0, "off axis", "AUX 1/effect_0/axis"), (0, 197, 112, "low cut", "AUX 1/effect_0/hp"), (1, 155, 112, "off axis", "AUX 2/effect_0/axis"), (1, 197, 112, "low cut", "AUX 2/effect_0/hp"), (2, 155, 112, "damp", "AUX 3/effect_0/room_damp"), (2, 197, 112, "low cut", "AUX 3/effect_0/room_hp")] as [(Int, CGFloat, CGFloat, String, String)] {
            let p = strip(n, x, up), other = key.replacingOccurrences(of: "AUX 3", with: "AUX 4")
            let a = model.controls[key]?.isOn; await click(p.x, p.y, 5); let b = model.controls[key]?.isOn, same = model.controls[other]?.isOn == b; await click(p.x, p.y, 5)
            print("desk switch \(strips[n].name) \(name): \(a != nil && b == !a! && same && model.controls[key]?.isOn == a ? "right" : "WRONG")")
        }
        // A solo mutes the others on the pedal, and the MUTE buttons keep showing the user's own.
        model.setMute(OxModel.soloChannels, false); try? await Task.sleep(for: .milliseconds(200))
        func silent() -> String { OxModel.muteKeys.map { model.controls[$0]?.isOn == true ? "1" : "0" }.joined() }
        let soloAt = (0..<3).map { strip($0, 197, 66) }, muteAt = strip(0, 155, 66)
        await click(soloAt[2].x, soloAt[2].y, 5); let s1 = silent(); picture("solo")
        await click(soloAt[0].x, soloAt[0].y, 5); let s2 = silent()
        await click(muteAt.x, muteAt.y, 5); let s3 = silent(), out = !model.solo.contains("AUX 1") && model.isMuted("AUX 1")
        await click(muteAt.x, muteAt.y, 5); await click(soloAt[2].x, soloAt[2].y, 5); let s4 = silent()
        await click(soloAt[1].x, soloAt[1].y, 5); let s5 = silent(); await click(soloAt[1].x, soloAt[1].y, 5)
        print("desk solo: \(s1) \(s2) \(s3) \(s4) \(s5); \(s1 == "1100" && s2 == "0100" && s3 == "1100" && out && s4 == "0000" && s5 == "1011" && silent() == "0000" ? "right" : "WRONG")")
        // Typing a value: Return sets it, Escape doesn't, and what isn't a value stays there. The formulas, against what a real pedal read.
        let sums = Typed.check("desktop/src/check/measured.json")
        print("typed values: \(sums.count) checked, \(sums.wrong.isEmpty ? "right" : "WRONG: " + sums.wrong.prefix(6).joined(separator: "; "))")
        // A file: exported, the sound changed, and imported again.
        let files = PresetFile.check("desktop/src/check/files.json"), gain0 = model.controls["AUX 1/out/gain"]?.normalized, cab0 = model.cab, text = await model.exportPreset()?.text ?? ""
        model.set(["AUX 1/out/gain"], 0.2); model.setCab((cab0 + 1) % 22); await model.importPreset(text)
        print("preset files: \(files.count) checked \(files.wrong.prefix(4)), \(text.split(separator: "\n").count) lines, imported “\(model.imported)”; \(files.wrong.isEmpty && !model.imported.isEmpty && model.edited && model.notice == nil && model.cab == cab0 && model.controls["AUX 1/out/gain"]?.normalized == gain0 ? "right" : "WRONG")")
        picture("imported")
        // A new preset, from the question it asks over changes.
        model.askNew(); try? await Task.sleep(for: .milliseconds(700)); let asks = model.prompt == .new; picture("new question")
        model.prompt = nil; try? await Task.sleep(for: .milliseconds(700)); let cab1 = model.cab; await model.newPreset(); try? await Task.sleep(for: .milliseconds(200)); picture("new")
        let level = model.controls["AUX 1/out/gain"]?.normalized ?? -1, flat = NewPreset.sound().allSatisfy { model.controls[$0.key]?.normalized == $0.value }
        model.askSaveAs(); let draft = model.draftName; model.prompt = nil; try? await Task.sleep(for: .milliseconds(700))
        print("new preset: asks \(asks), \(Typed.reading("AUX 1/out/gain", level) ?? 99) dB, suggests “\(draft)”; \(asks && flat && abs(Typed.reading("AUX 1/out/gain", level) ?? 99) < 0.01 && model.isNew && model.edited && model.userPreset == nil && model.cab == cab1 && draft == NewPreset.name && model.notice == nil ? "right" : "WRONG")")
        await model.importPreset(text)
        // The system's dialogs open, also right after the question, and cancelling them changes nothing.
        model.askImport(); try? await Task.sleep(for: .milliseconds(700)); let asked = model.prompt == .importFile
        model.prompt = nil; PresetFile.open(model); try? await Task.sleep(for: .milliseconds(1500))
        let opens = window.attachedSheet as? NSOpenPanel; opens?.cancel(nil); try? await Task.sleep(for: .milliseconds(900))
        PresetFile.export(model); try? await Task.sleep(for: .milliseconds(1500))
        let saves = window.attachedSheet as? NSSavePanel, suggested = saves?.nameFieldStringValue ?? "-"; saves?.cancel(nil); try? await Task.sleep(for: .milliseconds(900))
        print("file dialogs: asked \(asked), open \(opens != nil), save as “\(suggested)”; \(asked && opens != nil && saves != nil && !(saves is NSOpenPanel) && suggested.hasPrefix(model.imported) && window.attachedSheet == nil && model.notice == nil ? "right" : "WRONG")")
        func field() -> NSTextView? { window.firstResponder as? NSTextView }
        func write(_ at: CGPoint, _ text: String, _ key: Selector?) async -> Bool {
            await click(at.x, at.y, 14)
            guard let f = field() else { return false }
            let all = f.selectedRange().length == f.string.utf16.count
            f.insertText(text, replacementRange: f.selectedRange()); try? await Task.sleep(for: .milliseconds(60))
            if let key { f.doCommand(by: key) }
            try? await Task.sleep(for: .milliseconds(200))
            return all
        }
        func reads(_ key: String) -> Double { (Typed.reading(key, model.controls[key]?.normalized ?? -1) ?? 999).rounded(to: 100) }
        let enter = #selector(NSResponder.insertNewline(_:)), escape = #selector(NSResponder.cancelOperation(_:)), volume = strip(0, 95, 52), gain = "AUX 1/out/gain"
        let y1 = await write(volume, "-6.5", enter), v1 = reads(gain), shut1 = field() == nil
        let y2 = await write(volume, "3", escape), v2 = reads(gain), shut2 = field() == nil
        let y3 = await write(volume, "loud", enter), v3 = reads(gain), still = field() != nil; picture("typing")
        let y4 = await write(strip(2, 181, 216), "30 L", enter), b4 = [reads("AUX 3/effect_0/room_balance"), reads("AUX 4/effect_0/room_balance")]
        let y5 = await write(strip(2, 95, 52), "-12", nil); await click(muteAt.x, muteAt.y, 15); let b5 = [reads("AUX 3/out/gain"), reads("AUX 4/out/gain")], shut5 = field() == nil; await click(muteAt.x, muteAt.y, 15)
        print("typing: opened \([y1, y2, y3, y4, y5]), \(v1) \(v2) \(v3) \(b4) \(b5), closed \([shut1, shut2, !still, shut5]); \([y1, y2, y3, y4, y5, shut1, shut2, still, shut5].allSatisfy { $0 } && [v1, v2, v3] == [-6.5, -6.5, -6.5] && b4 == [-30, -30] && b5 == [-12, -12] ? "right" : "WRONG")")
        // Pan reads L, C or R, and catches at the centre on its way.
        func pan() -> Control? { model.controls["AUX 1/out/pan"] }
        let p0 = pan()?.side ?? "?", knob = strip(0, 181, 248)
        await send(.leftMouseDown, knob.x, knob.y, 9)
        for k in 1...9 { await send(.leftMouseDragged, knob.x, knob.y - CGFloat(5 * k), 9) }
        let p1 = pan()?.side ?? "?", exact = pan()?.normalized == 0.5
        for k in 10...13 { await send(.leftMouseDragged, knob.x, knob.y - CGFloat(5 * k), 9) }
        await send(.leftMouseUp, knob.x, knob.y - 65, 9)
        let tidy = [("-5.96e-08", 0.49999997), ("0.00800005", 0.504), ("-0.472", 0.264), ("1", 1.0), ("-0.0 dB", 0.5), ("-16.71", 0.65), ("4.00 k", 0.3)].compactMap { (t, n) -> String? in guard var c = pan() else { return nil }; c.text = t; c.normalized = n; return "\(t) = \(c.shown) or \(c.side)" }
        print("pan knob: \(p0) -> \(p1) (exact centre \(exact)) -> \(pan()?.side ?? "?"); texts: \(tidy)")
        // The cap only switches the effect; the arrow beside it only opens its page.
        let power = "master_enable", keys: [(name: String, at: CGPoint, on: () -> Bool?, tab: OxModel.Tab, target: OxModel.EQTarget?)] = [
            ("mic 1 EQ", strip(0, 197, 158), { model.controls["AUX 1/effect_1/" + power]?.isOn }, .eq, .mic1), ("mic 2 EQ", strip(1, 197, 158), { model.controls["AUX 2/effect_1/" + power]?.isOn }, .eq, .mic2),
            ("room EQ", strip(2, 197, 158), { let a = model.controls["AUX 3/effect_1/" + power]?.isOn; return a == model.controls["AUX 4/effect_1/" + power]?.isOn ? a : nil }, .eq, .room),
            ("master EQ", strip(3, 91, 112), { model.controls["MASTER/effect_0/" + power]?.isOn }, .eq, .master), ("compressor", strip(3, 143, 112), { model.compressorOn }, .comp, nil),
            ("delay", strip(3, 91, 66), { model.controls["MASTER/effect_2/power"]?.isOn }, .delay, nil), ("reverb", strip(3, 143, 66), { model.controls["MASTER/effect_3/power"]?.isOn }, .reverb, nil)]
        for k in keys {
            model.tab = .cab; model.eqTarget = k.name == "master EQ" ? .room : .master
            let a = k.on(); await click(k.at.x, k.at.y, 6)
            let b = k.on(), stayed = model.tab == .cab
            await click(k.at.x + 25, k.at.y, 7)
            let c = k.on(), opened = model.tab == k.tab && (k.target == nil || model.eqTarget == k.target)
            await click(k.at.x, k.at.y, 8)
            print("key \(k.name): \(a.map(String.init) ?? "?") -> \(b.map(String.init) ?? "?") -> \(k.on().map(String.init) ?? "?"); \(a != nil && b == !a! && c == b && k.on() == a && stayed && opened ? "right" : "WRONG (stayed \(stayed), opened \(opened))")")
        }
        let was = model.bypassed
        let pedal = strip(3, 122, 286); await click(pedal.x, pedal.y, 1)
        try? await Task.sleep(for: .milliseconds(250)) // the lever takes a moment
        picture("bypassed")
        print("desk main switch: \(was) -> \(model.bypassed), \(model.bypassed == !was ? "right" : "WRONG"); key window \(window.isKeyWindow), active \(NSApp.isActive)")
        await click(right - 57, 48, 7)
        print("click on Save As: \(model.prompt == nil ? "nothing" : "asks")")
        model.prompt = nil
        try? await Task.sleep(for: .milliseconds(700)) // the app can't quit while the sheet is closing
        }
        if part == "clicks" { return }
        let window0 = window.frame
        await graphChecks(model, v, { await send($0, $1, $2, $3, clicks: $4) }, picture)
        // The rack's units: a knob, a choice and the switch of each, at their places in the 1120 x 840 window.
        window.setFrame(NSRect(x: window0.minX, y: window0.minY, width: 1120, height: 840), display: true); try? await Task.sleep(for: .milliseconds(300))
        for (tab, knob, key, spot, choice, power, on) in [
            (.comp, (361, 316), "MASTER/effect_1/input", (822, 356), "MASTER/effect_1/ratio", (1017, 377), OxModel.compressorSwitch),
            (.delay, (355, 301), "MASTER/effect_2/delay_a", (875, 308), "MASTER/effect_2/mode", (1028, 195), "MASTER/effect_2/power"),
            (.reverb, (849, 253), "MASTER/effect_3/mix", (1028, 260), "MASTER/effect_3/plate_a_b_c", (467, 383), "MASTER/effect_3/power")] as [(OxModel.Tab, (CGFloat, CGFloat), String, (CGFloat, CGFloat), String, (CGFloat, CGFloat), String)] {
            model.tab = tab; try? await Task.sleep(for: .milliseconds(250))
            let a = model.controls[key]?.normalized ?? -1; await drag(knob.0, knob.1); let b = model.controls[key]?.normalized ?? -1
            let c = model.controls[choice]?.index ?? -1; await click(spot.0, spot.1, 10); let d = model.controls[choice]?.index ?? -1
            let e = model.controls[on]?.normalized ?? -1; await click(power.0, power.1, 11); let f = model.controls[on]?.normalized ?? -1
            picture("rack-\(tab.rawValue)")
            print("key rack \(tab.rawValue): knob \(a) -> \(b), choice \(c) -> \(d), power \(e) -> \(f); \(b < a && c != d && e != f ? "right" : "WRONG")")
        }
        // The delay's pans: linked, moving B moves A the other way; apart, A stays.
        model.tab = .delay; try? await Task.sleep(for: .milliseconds(250))
        func pans() -> [Double] { [OxModel.panA, OxModel.panB].map { model.controls[$0]?.normalized ?? -1 } }
        let p0 = pans(); await drag(628, 422); let p1 = pans(); await click(557, 420, 12); await drag(628, 422); let p2 = pans()
        print("key delay pans: \(p0) -> \(p1), link off -> \(p2); \(p1[1] < p0[1] && abs(p1[0] + p1[1] - 1) < 1e-6 && p2[1] < p1[1] && p2[0] == p1[0] ? "right" : "WRONG")")
        let times = [OxModel.timeA, OxModel.timeB].map { model.controls[$0]?.normalized ?? -1 }
        model.set([OxModel.timeA], 0.5); await drag(452, 300); let t2 = [OxModel.timeA, OxModel.timeB].map { model.controls[$0]?.normalized ?? -1 }
        print("key delay times, linked: \(times) -> \(t2); \(times[0] == times[1] && t2[1] < 0.5 && abs(t2[0] - t2[1]) < 1e-6 ? "right" : "WRONG")")
        // What is typed goes by the mode it's in.
        let modeKey = "MASTER/effect_2/mode", mode0 = model.controls[modeKey]?.index ?? 0
        let typedIn = [0, 3, 4].map { n -> Double in model.choose([modeKey], n); return Typed.position(Typed.key(OxModel.timeA, model.controls), shows: "20.0 ms", "20") ?? -1 }
        model.choose([modeKey], mode0)
        print("key delay times typed in dual, chorus and flanger: \(typedIn); \(zip(typedIn, [0.00667, 0.16, 0.859]).allSatisfy { abs($0 - $1) < 1e-3 } ? "right" : "WRONG")")
        await click(991, 428, 13); let wave = model.controls["MASTER/effect_2/lfo"]?.index
        print("key delay LFO: triangle 90 is position \(wave ?? -1); \(wave == 4 ? "right" : "WRONG")")
        picture("pans")
        // Times in seconds, as the pedal writes them from one second up: the displays keep their size and the echoes show.
        for (key, text) in [(OxModel.timeA, "1.16 s"), (OxModel.timeB, "620 ms")] { model.pretend(key, reads: text) }
        print("key delay echoes: \(milliseconds("1.16 s")) \(milliseconds("420 ms")) \(milliseconds("74.3 ms")) \(milliseconds("1/4")); \(milliseconds("1.16 s") == 1160 && milliseconds("420 ms") == 420 && milliseconds("74.3 ms") == 74.3 && milliseconds("1/4") == 0 ? "right" : "WRONG")")
        try? await Task.sleep(for: .milliseconds(150)); picture("seconds")
        // In a very large window the strips keep their proportions and stay centred, and the faders still follow the mouse.
        model.tab = .cab; model.togglePresets()
        window.setFrame(NSRect(x: 0, y: 0, width: 1904, height: 1152), display: true); try? await Task.sleep(for: .milliseconds(400))
        let size = v.bounds.size, l0 = level("AUX 1/out/"), cap = strip(0, 104, 170)
        await drag(cap.x, cap.y)
        picture("big")
        for tab in [OxModel.Tab.eq, .comp, .delay, .reverb] { model.tab = tab; try? await Task.sleep(for: .milliseconds(250)); picture("big-\(tab.rawValue)") }
        print("desk in a \(Int(size.width)) x \(Int(size.height)) window: mic 1 fader dragged 40 points down \(l0) -> \(level("AUX 1/out/"))")
        model.togglePresets(); window.setFrame(window0, display: true)
    }

    /// Drags every point of the EQ graph: the frequency and gain must follow the mouse.
    private func graphChecks(_ model: OxModel, _ v: NSView, _ send: (NSEvent.EventType, CGFloat, CGFloat, Int, Int) async -> Void, _ picture: (String) -> Void) async {
        func find(_ v: NSView) -> NSView? { v.bounds.width > 600 && String(describing: type(of: v)) == "Surface" ? v : v.subviews.lazy.compactMap(find).first }
        for target in [OxModel.EQTarget.mic1, .room] {
            model.tab = .eq; model.eqTarget = target; try? await Task.sleep(for: .milliseconds(350))
            guard let graph = find(v) else { print("key graph: WRONG, not found"); return }
            let s = graph.bounds.size, all = target.prefixes
            func value(_ k: String, _ side: Int = 0) -> Double { model.controls[all[side] + k]?.normalized ?? -1 }
            func place(_ b: EQBand) -> CGPoint {
                let p = graph.convert(CGPoint(x: EQGraph.x(b.freq(value(b.rawValue + "_freq")), s), y: EQGraph.y(EQBand.gain(value(b.rawValue + "_gain")), s)), to: nil)
                return CGPoint(x: p.x, y: v.bounds.height - p.y)
            }
            for b in target == .mic1 ? EQBand.allCases : [.mf] {
                let id = b.rawValue, p = place(b), f0 = b.freq(value(id + "_freq")), g0 = EQBand.gain(value(id + "_gain")), q0 = value(id + "_q")
                await send(.leftMouseDown, p.x, p.y, 30, 1)
                for k in 1...6 { await send(.leftMouseDragged, p.x + CGFloat(5 * k), p.y - CGFloat(4 * k), 30, 1) }
                if let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 40, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:)) { graph.scrollWheel(with: e) }
                let f = b.freq(value(id + "_freq")), g = EQBand.gain(value(id + "_gain")), q = value(id + "_q")
                if b == .mf { try? await Task.sleep(for: .milliseconds(150)); picture("graph-\(target.rawValue)") }
                await send(.leftMouseUp, p.x + 30, p.y - 24, 30, 1)
                let wantF = f0 * pow(10, 90 / Double(s.width)), wantG = g0 + 24 / Double(s.height / 2 - 6) * 21, linked = all.indices.allSatisfy { value(id + "_freq", $0) == value(id + "_freq") && value(id + "_gain", $0) == value(id + "_gain") }
                let after = place(b), on = model.controls[all[0] + id + "_enable"]?.isOn == true
                await send(.leftMouseDown, after.x, after.y, 31, 2); await send(.leftMouseUp, after.x, after.y, 31, 2); try? await Task.sleep(for: .milliseconds(100))
                let off = model.controls[all[0] + id + "_enable"]?.isOn == false
                print("key graph \(target.rawValue) \(b.title): \(Int(f0)) -> \(Int(f)) Hz (wanted \(Int(wantF))), \(String(format: "%.1f -> %.1f dB (wanted %.1f), Q %.3f -> %.3f", g0, g, wantG, q0, q)); \(abs(f / wantF - 1) < 0.01 && abs(g - wantG) < 0.1 && q > q0 && linked && on && off ? "right" : "WRONG (linked \(linked), on \(on), off \(off))")")
            }
        }
    }
}
