import AppKit
import OxKit
import UniformTypeIdentifiers

/// The file of a preset, `.oxstomp`: JSON with the name, the cabinet, the microphones and where every control stands.
/// The same as in `desktop/src/app/file.ts`: change both. The files come from other people, so nothing in them is trusted.
enum PresetFile {
    static let fileExtension = "oxstomp", formatName = "oxstomp-preset", formatVersion = 1, longest = 1_000_000
    struct Sound { var name: String, cab: Int, mics: [Int], controls: [String: Double], skipped = 0 }

    /// The cabinet and the microphones go by themselves, and the effects follow them. The output's mute is the bypass, which isn't part of the sound.
    static func carries(_ key: String) -> Bool { key.range(of: #"^(AUX [12]/effect_0/(cab|mic)|AUX [34]/effect_0/cabinet|MASTER/out/mute)$"#, options: .regularExpression) == nil }

    /// One control per line: its position, which is what counts, and what the pedal reads there, for people.
    static func write(_ s: Sound, _ controls: [String: Control], firmware: String) -> String {
        func number(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : "\(v)" }
        let lines = s.controls.keys.sorted().map { "    \(quoted($0)): [\(number(s.controls[$0]!)), \(quoted(controls[$0]?.text ?? ""))]" }
        return """
        {
          "format": "\(formatName)",
          "version": \(formatVersion),
          "name": \(quoted(s.name)),
          "firmware": \(quoted(firmware)),
          "cabinet": \(s.cab),
          "mics": [\(s.mics.map(String.init).joined(separator: ", "))],
          "controls": {
        \(lines.joined(separator: ",\n"))
          }
        }

        """
    }
    private static func quoted(_ t: String) -> String {
        (try? JSONSerialization.data(withJSONObject: t, options: [.fragmentsAllowed, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    }

    /// What a file holds that this pedal has too. `skipped` counts the settings that are only in the file or only in the pedal.
    static func read(_ text: String, _ here: [String: Control]) throws -> Sound {
        let damaged = OxError.refused("This preset file is damaged, so nothing was changed.")
        let plain = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        guard text.utf16.count <= longest, let file = (try? JSONSerialization.jsonObject(with: Data(plain.utf8))) as? [String: Any], file["format"] as? String == formatName else {
            throw OxError.refused("This isn't an OX Stomp preset file, so nothing was changed.")
        }
        /// JSON's true would pass for 1.
        func number(_ v: Any?) -> Double? { (v as? NSNumber).flatMap { CFGetTypeID($0) == CFBooleanGetTypeID() ? nil : $0.doubleValue } }
        func whole(_ v: Any?, _ most: Int) -> Int? { number(v).flatMap { $0 == $0.rounded() && $0 >= 0 && $0 <= Double(most) ? Int($0) : nil } }
        func last(_ key: String) -> Int { (here[key]?.options.count ?? 0) - 1 }
        guard let version = whole(file["version"], 1_000_000), version >= 1 else { throw damaged }
        guard version <= formatVersion else { throw OxError.refused("This preset file was made by a newer version of the app. Update the app to import it.") }
        guard let name = file["name"] as? String, let cab = whole(file["cabinet"], last("AUX 1/effect_0/cab")), let list = file["mics"] as? [Any], list.count == 2,
              let a = whole(list[0], last("AUX 1/effect_0/mic")), let b = whole(list[1], last("AUX 2/effect_0/mic")), let entries = file["controls"] as? [String: Any] else { throw damaged }
        var controls: [String: Double] = [:]
        for (key, v) in entries {
            guard let at = number((v as? [Any])?.first), (0...1).contains(at) else { throw damaged }
            if here[key] != nil, carries(key) { controls[key] = at }
        }
        let wanted = here.keys.filter(carries).count
        guard controls.count * 2 >= wanted else { throw damaged } // it would leave a mixture of two sounds
        let title = Preset.tidy(name)
        return Sound(name: title.isEmpty ? "Imported" : title, cab: cab, mics: [a, b], controls: controls, skipped: entries.count + wanted - 2 * controls.count)
    }

    /// Whether a control stands where the file says. The ones with options only have to be on the same one.
    static func agrees(_ c: Control, _ at: Double) -> Bool {
        var other = c; other.normalized = at
        return c.options.count > 1 ? c.index == other.index : abs(c.normalized - at) < 1e-4
    }

    /// The links are off meanwhile, or the pedal would move what they join, and what changes the meaning of others goes first.
    static func inOrder(_ keys: [String]) -> (links: [String], rest: [String]) {
        func ends(_ k: String, _ names: [String]) -> Bool { names.contains { k.hasSuffix("/" + $0) } }
        let links = keys.filter { ends($0, ["link", "pan_link"]) }, rest = keys.filter { !ends($0, ["link", "pan_link"]) }, first = ["a_b_select", "mode", "sync"]
        return (links, rest.filter { ends($0, first) } + rest.filter { !ends($0, first) })
    }

    /// To suggest a name for the file: what Windows doesn't take is left out too.
    static func fileName(_ name: String) -> String {
        let plain = Preset.tidy(name).replacingOccurrences(of: #"[<>"|?*]"#, with: "-", options: .regularExpression).replacingOccurrences(of: #"[. ]+$"#, with: "", options: .regularExpression)
        return (plain.isEmpty ? "Preset" : plain) + "." + fileExtension
    }

    // MARK: The system's dialogs

    private static var types: [UTType] { UTType(filenameExtension: fileExtension).map { [$0] } ?? [] }

    @MainActor static func export(_ model: OxModel) {
        guard let window = NSApp.mainWindow ?? NSApp.windows.first(where: \.isVisible) else { return }
        Task {
            guard let file = await model.exportPreset() else { return }
            let panel = NSSavePanel()
            panel.allowedContentTypes = types; panel.nameFieldStringValue = fileName(file.name)
            guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return }
            do { try Data(file.text.utf8).write(to: url, options: .atomic) } catch { model.notice = "The preset wasn't exported. \(error.localizedDescription)" }
        }
    }

    @MainActor static func open(_ model: OxModel) {
        guard let window = NSApp.mainWindow ?? NSApp.windows.first(where: \.isVisible) else { return }
        Task {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = types
            guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return }
            do {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                await model.importPreset(size > longest ? "" : String(data: try Data(contentsOf: url), encoding: .utf8) ?? "")
            } catch { model.notice = "The file couldn't be read. \(error.localizedDescription)" }
        }
    }

    /// The files in `desktop/src/check/files.json`, good and bad. Returns what is wrong.
    static func check(_ path: String) -> (count: Int, wrong: [String]) {
        guard let data = FileManager.default.contents(atPath: path), let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let counts = all["here"] as? [String: Int], let written = all["written"] as? String, let cases = all["cases"] as? [[Any]] else { return (0, ["can't read \(path)"]) }
        var count = 0, wrong: [String] = []
        func expect(_ ok: Bool, _ what: @autoclosure () -> String) { count += 1; if !ok { wrong.append(what()) } }
        func control(_ options: Int, _ at: Double = 0, _ text: String = "") -> Control { Control(path: "", ["normalized_value": at, "string_value": text, "string_values": (0..<options).map(String.init)])! }
        let here = counts.mapValues { control($0) }
        for c in cases {
            guard let what = c[0] as? String, let text = c[1] as? String, let refused = c[2] as? String, let skipped = c[3] as? Int else { wrong.append("\(c)"); continue }
            do {
                let got = try read(text, here)
                expect(refused.isEmpty && got.skipped == skipped && got.controls.keys.allSatisfy { counts[$0] != nil && $0 != "MASTER/out/mute" }, "file, \(what): \(got)")
            } catch { expect(!refused.isEmpty && error.localizedDescription.contains(refused), "file, \(what): \(error.localizedDescription)") }
        }
        expect((try? read(written + String(repeating: " ", count: longest), here)) == nil, "a huge file")
        if let got = try? read(written, here), let file = (try? JSONSerialization.jsonObject(with: Data(written.utf8))) as? [String: Any], let name = file["name"] as? String, let list = file["controls"] as? [String: [Any]] {
            expect(got.name == "Ñandú - \"2\"" && got.cab == 14 && got.mics == [2, 5] && got.controls["MASTER/effect_2/mode"] == 0.75, "read back: \(got)")
            var sound = got; sound.name = name
            let text = write(sound, list.mapValues { control(0, $0[0] as? Double ?? -1, $0[1] as? String ?? "") }, firmware: "2.0.2")
            expect(text == written, "as written: \(text)")
        } else { wrong.append("the good file can't be read") }
        expect(agrees(control(5, 0.75), 0.7501) && !agrees(control(5, 0.75), 0.5) && agrees(control(0, 0.5), 0.50005) && !agrees(control(0, 0.5), 0.501), "where a control stands")
        let order = inOrder(["a/link", "a/time", "a/mode", "a/pan_link", "a/sync"])
        expect(order.links == ["a/link", "a/pan_link"] && order.rest == ["a/mode", "a/sync", "a/time"], "the order of writing: \(order)")
        let neutral = all["neutral"] as? [String: Double] ?? [:], ours = NewPreset.sound()
        expect(neutral.count > 200 && ours.count == neutral.count && neutral.allSatisfy { abs((ours[$0.key] ?? -1) - $0.value) < 1e-9 }, "a new preset: \(ours.filter { neutral[$0.key] != $0.value }.prefix(3))")
        expect(NewPreset.sound { counts[$0] != nil }.keys.sorted() == ["AUX 1/out/gain", "AUX 1/out/pan", "MASTER/effect_2/mix", "MASTER/effect_2/mode"], "a new preset only has what the pedal has")
        let names = ["A/B: \"x\"?", "..", "Solo.", "Ñandú 2"].map(fileName)
        expect(names == ["A-B- -x--.oxstomp", "Preset.oxstomp", "Solo.oxstomp", "Ñandú 2.oxstomp"], "names of files: \(names)")
        return (count, wrong)
    }
}
