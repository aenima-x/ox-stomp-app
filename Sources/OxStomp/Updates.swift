import AppKit
import SwiftUI

/// Tells that there is a newer release on GitHub. It only opens the download page: the apps aren't signed, so they don't replace themselves.
/// `desktop/src/app/updates.ts` and `desktop/src/updates.ts` do the same; change them together.
@MainActor
final class Updates: ObservableObject {
    static let shared = Updates()
    nonisolated static let page = URL(string: "https://github.com/aenima-x/ox-stomp-app/releases/latest")!
    nonisolated private static let source = URL(string: "https://api.github.com/repos/aenima-x/ox-stomp-app/releases/latest")!
    nonisolated private static let day: TimeInterval = 86_400

    private let env = ProcessInfo.processInfo.environment
    /// Demo mode remembers nothing.
    private lazy var store: UserDefaults? = env["OX_DEMO"] == nil ? .standard : nil
    /// A debug binary has no bundle, and so no version. OX_VERSION pretends to be another one.
    private lazy var bundled = env["OX_VERSION"] ?? (env["OX_DEMO"] == nil && env["OX_SELFTEST"] == nil ? Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String : nil)
    var current: String { bundled ?? "0.0.0" }

    /// The version to offer, unless it was dismissed.
    @Published private(set) var available: String?
    @Published private(set) var automatic = true
    private var checking = false

    /// When the app opens: what the last check found, and a new one if a day has gone by. If it fails, it says nothing and the next opening tries again.
    func start() {
        automatic = store?.object(forKey: "checksForUpdates") as? Bool ?? true
        guard automatic, bundled != nil else { return }
        offer(store?.string(forKey: "latestVersion"))
        if let last = store?.object(forKey: "lastUpdateCheck") as? Date, (0..<Self.day).contains(Date().timeIntervalSince(last)) { return }
        Task { _ = await check() }
    }

    func setAutomatic(_ on: Bool) {
        store?.set(on, forKey: "checksForUpdates"); automatic = on
        if on { start() } else { available = nil }
    }

    func open() { NSWorkspace.shared.open(Self.page) }
    /// Not shown again until there is another version.
    func dismiss() { store?.set(available, forKey: "dismissedVersion"); available = nil }

    private func offer(_ version: String?) {
        available = version.flatMap { Self.isNewer($0, than: current) && $0 != store?.string(forKey: "dismissedVersion") ? $0 : nil }
    }

    /// The latest version, or nil if it couldn't be known.
    private func check() async -> String? {
        var request = URLRequest(url: Self.source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("OX-Stomp", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral); defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200, let version = Self.version(in: data) else { return nil }
        store?.set(version, forKey: "latestVersion"); store?.set(Date(), forKey: "lastUpdateCheck")
        if automatic { offer(version) }
        return version
    }

    /// From the menu: it always answers.
    func ask() {
        guard !checking else { return }
        checking = true
        Task {
            let version = await check(), alert = NSAlert()
            checking = false
            let newer = version.map { Self.isNewer($0, than: current) } ?? false
            if let version, newer {
                alert.messageText = "OX Stomp \(version) is available"; alert.informativeText = "You have \(current)."
                alert.addButton(withTitle: "Download…"); alert.addButton(withTitle: "Later")
            } else if version != nil {
                alert.messageText = "OX Stomp is up to date"; alert.informativeText = "You have \(current), the latest version."
            } else {
                alert.messageText = "Couldn't check for updates"; alert.informativeText = "GitHub didn't answer. Check your internet connection and try again."
            }
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.sheetParent == nil && $0.canBecomeMain }) else { return }
            if await alert.beginSheetModal(for: window) == .alertFirstButtonReturn, newer { open() }
        }
    }

    /// Developer aid: shows the notice in the demo.
    func pretend(_ version: String) { offer(version) }

    /// Three numbers, with or without the tag's "v". Anything else isn't a version.
    nonisolated static func numbers(_ text: String) -> [Int]? {
        let parts = (text.hasPrefix("v") ? String(text.dropFirst()) : text).split(separator: ".", omittingEmptySubsequences: false)
        let all = parts.compactMap { p in p.count <= 6 && !p.isEmpty && p.allSatisfy { ("0"..."9").contains($0) } ? Int(p) : nil }
        return parts.count == 3 && all.count == 3 ? all : nil
    }
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        guard let a = numbers(a), let b = numbers(b) else { return false }
        return b.lexicographicallyPrecedes(a)
    }
    /// From GitHub's answer about the latest release, without the "v".
    nonisolated static func version(in data: Data) -> String? {
        guard let tag = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["tag_name"] as? String else { return nil }
        return numbers(tag)?.map(String.init).joined(separator: ".")
    }

    /// What is wrong, if anything. The same cases as in `desktop/src/check/offline.ts`.
    nonisolated static func selfCheck() -> [String] {
        let pairs: [(String, String, Bool)] = [("1.3.1", "1.3.0", true), ("1.10.0", "1.9.9", true), ("2.0.0", "1.99.99", true), ("v1.4.0", "1.3.0", true), ("1.3.0", "1.3.0", false), ("1.2.9", "1.3.0", false), ("1.9.0", "1.10.0", false),
                                               ("1.4", "1.3.0", false), ("1.4.0-beta", "1.3.0", false), ("1..4", "1.3.0", false), ("", "1.3.0", false)]
        let answers: [(String, String?)] = [(#"{"tag_name":"v1.4.0","html_url":"https://example.com"}"#, "1.4.0"), (#"{"tag_name":"solo"}"#, nil), (#"{"tag_name":4}"#, nil), (#"{"message":"Not Found"}"#, nil), ("[]", nil), ("<html>", nil)]
        return pairs.filter { isNewer($0.0, than: $0.1) != $0.2 }.map { "\($0.0) over \($0.1)" } + answers.filter { version(in: Data($0.0.utf8)) != $0.1 }.map { "answer \($0.0)" }
    }
}

/// Small, so that the pages keep their room.
struct UpdateNotice: View {
    @ObservedObject var updates = Updates.shared
    var body: some View {
        if let version = updates.available {
            HStack(spacing: 0) {
                Button { updates.open() } label: {
                    HStack(spacing: 5) { Image(systemName: "arrow.down.circle.fill"); Text("Version \(version) available") }.font(Theme.label(11)).fixedSize().padding(.leading, 9).padding(.trailing, 4).frame(height: 24).contentShape(Rectangle())
                }.help("Open the download page. You have \(updates.current)")
                Button { updates.dismiss() } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 22, height: 24).contentShape(Rectangle()) }
                    .help("Hide until there is another version").accessibilityLabel("Dismiss the update")
            }
            .buttonStyle(.plain).foregroundStyle(Theme.amber)
            .background(Capsule().fill(Theme.amber.opacity(0.13)).overlay(Capsule().strokeBorder(Theme.amber.opacity(0.35))))
        }
    }
}
