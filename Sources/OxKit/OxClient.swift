import Foundation

public enum OxError: LocalizedError {
    case cannotOpen(Int32), disconnected, timeout(String), pedal(String), forbidden(String), unexpected(String), refused(String)
    public var errorDescription: String? {
        switch self {
        case .cannotOpen(let e): return e == EBUSY ? "Another app is using the pedal. Quit UA Connect and try again." : "Couldn't open the port (\(String(cString: strerror(e))))."
        case .disconnected: return "The pedal was disconnected."
        case .timeout(let what): return "The pedal didn't respond (\(what))."
        case .pedal(let m) where OxClient.passing.contains(m): return "The pedal couldn't store the last change, even after several tries (\(m)). The window shows what it has now."
        case .pedal(let m): return "The pedal rejected the command: \(m)."
        case .forbidden(let p): return "Command blocked for safety: \(p)."
        case .unexpected(let m): return "Unexpected response: \(m)."
        case .refused(let why): return why
        }
    }
}

/// `mixer` is the pedal's internal audio engine. It is only read, for its meters.
public enum Service: Int, Sendable { case panel = 4715, engine = 4718, mixer = 4740, system = 4792 }

/// Everything this app is ever allowed to change. Firmware, registration, reboot, preset folders
/// and imports are deliberately unreachable. Presets are only written through `OxClient`'s own
/// calls, which refuse factory presets.
enum WritePolicy {
    static let panelProperties: Set<String> = ["bypassed", "current_cab_selection", "current_mic1_selection", "current_mic2_selection", "current_rig_index", "right_footswitch_mode"]
    static let rigUIDs = Set((1...6).map { "rig_uid_\($0)" }), rigSlots = Set(["A", "B", "C", "D"].map { "rig_\($0)_index" })
    static let presets = "/presets/devices/ox-stomp"
    static let presetLoad = presets + "/load"
    static let presetWrites = Set(["save", "save_as", "rename", "delete"].map { presets + "/" + $0 })

    static func allowsSet(_ service: Service, _ path: String) -> Bool {
        switch service {
        case .panel:
            let prefix = "/panel/emperor_state/"
            guard path.hasPrefix(prefix) else { return false }
            let name = String(path.dropFirst(prefix.count))
            return panelProperties.contains(name) || rigUIDs.contains(name) || rigSlots.contains(name)
        case .engine: return path.hasPrefix("/devices/") && path.contains("/controls/") && path.hasSuffix("/normalized_value")
        case .mixer, .system: return false
        }
    }
    /// The pedal stores any rig assignment without checking it, so it's checked here.
    static func allowsValue(_ path: String, _ value: Any) -> Bool {
        let name = path.split(separator: "/").last.map(String.init) ?? ""
        if rigUIDs.contains(name) { return (value as? String)?.range(of: #"^[0-9a-f]{32}$"#, options: .regularExpression) != nil }
        if rigSlots.contains(name) { return (value as? Int).map((0...5).contains) ?? false }
        return true
    }
    static func allowsPost(_ service: Service, _ path: String) -> Bool { service == .engine && (path == presetLoad || presetWrites.contains(path)) }
}

public final class OxClient: @unchecked Sendable {
    private struct Route: Hashable { var port: Int; var path: String }
    private struct Waiter { var continuation: CheckedContinuation<Incoming, Error>; var label: String }

    private let port: SerialPort
    private let queue = DispatchQueue(label: "ox.client")
    /// Fixed per app, so that a crash does not leave an extra subscriber behind on the pedal.
    private let clientID: String
    private let session = UUID().uuidString.lowercased().prefix(8)
    // All state below is confined to `queue`.
    private var counter = 0
    private var waiters: [String: Waiter] = [:]
    private var ids: [Route: UInt64] = [:]
    private var routes: [UInt64: Route] = [:]
    private var unresolved: [UInt64: [Incoming]] = [:]
    private var handshake: CheckedContinuation<Void, Error>?
    private var ended = false

    /// Called on an internal queue with (service port, property path, new value).
    public var onChange: (@Sendable (Int, String, Any?) -> Void)?
    public var onDisconnect: (@Sendable () -> Void)?
    /// Frames dropped because they failed the checksum or could not be parsed.
    public private(set) var damagedFrames = 0

    /// Messages the pedal sent for connections other than this one.
    public private(set) var foreignFrames = 0

    public init(path: String, name: String) throws {
        clientID = "mac:" + name
        port = try SerialPort(path: path)
    }

    public func connect() async throws {
        port.startReading(frame: { [weak self] f in self?.queue.async { self?.receive(f) } },
                          ended: { [weak self] in self?.queue.async { self?.finish() } })
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            queue.async { [self] in
                guard !ended else { return c.resume(throwing: OxError.disconnected) }
                handshake = c
                do { try port.write(Cobs.encode([])) } catch { handshake = nil; c.resume(throwing: error) }
                queue.asyncAfter(deadline: .now() + 3) { [self] in
                    handshake?.resume(throwing: OxError.timeout("handshake")); handshake = nil
                }
            }
        }
        _ = try await gateway(.capabilities, ["deflate": true])
    }

    public func close() { port.close() }

    /// Tells the pedal to drop this client's subscriptions, then closes the port.
    public func disconnect() async {
        _ = try? await gateway(.disconnect, [:], timeout: 0.7)
        port.close()
    }

    // MARK: Operations

    public func get(_ service: Service, _ path: String) async throws -> Any? {
        try await request(service, path, .get, body: nil).data
    }
    public func node(_ service: Service, _ path: String) async throws -> (properties: [String: Any], children: [String]) {
        guard let d = try await get(service, path) as? [String: Any] else { throw OxError.unexpected(path) }
        let children = (d["children"] as? [[String: Any]] ?? []).compactMap { $0["path"] as? String }
        return (d["properties"] as? [String: Any] ?? [:], children)
    }
    @discardableResult
    public func set(_ service: Service, _ path: String, _ value: Any) async throws -> Any? {
        guard WritePolicy.allowsSet(service, path), WritePolicy.allowsValue(path, value) else { throw OxError.forbidden(path) }
        return try await request(service, path, .set, body: value).data
    }
    public func loadPreset(uid: String, device: String) async throws {
        try await post(.engine, WritePolicy.presetLoad, ["session_uid": device, "preset_uid": uid])
    }
    /// Stores the current sound as a new preset, which becomes the active one. Returns its id.
    /// If the name is taken the pedal adds "_1" instead of replacing anything.
    public func savePresetAs(name: String, device: String) async throws -> String {
        guard Self.isSafePresetName(name) else { throw OxError.forbidden("preset name") }
        guard let folder = try await node(.engine, WritePolicy.presets).properties["user_root"] as? String, !folder.isEmpty else { throw OxError.unexpected("no user folder") }
        let reply = try await post(.engine, WritePolicy.presets + "/save_as", ["session_uid": device, "name": name, "path": folder])
        guard let uid = (reply as? [String: Any])?["uid"] as? String else { throw OxError.unexpected("saving the preset") }
        return uid
    }
    /// Replaces a user preset with the current sound.
    public func savePreset(uid: String, device: String) async throws {
        try await requireUserPreset(uid)
        try await post(.engine, WritePolicy.presets + "/save", ["session_uid": device, "preset_uid": uid])
    }
    public func renamePreset(uid: String, name: String) async throws {
        guard Self.isSafePresetName(name) else { throw OxError.forbidden("preset name") }
        try await requireUserPreset(uid)
        try await post(.engine, WritePolicy.presets + "/rename", ["uid": uid, "name": name])
    }
    public func deletePreset(uid: String) async throws {
        try await requireUserPreset(uid)
        try await post(.engine, WritePolicy.presets + "/delete", ["uid": uid])
    }
    /// The name is also a file name on the pedal.
    static func isSafePresetName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 200 && !name.hasPrefix(".") && !name.contains { $0 == "/" || $0 == "\\" || $0.unicodeScalars.contains { $0.value < 32 || $0.value == 127 } }
    }
    private func requireUserPreset(_ uid: String) async throws {
        guard !uid.isEmpty, !uid.contains("/"), try await node(.engine, "\(WritePolicy.presets)/presets/\(uid)").properties["factory"] as? Bool == false else { throw OxError.forbidden("factory preset") }
    }
    @discardableResult
    func post(_ service: Service, _ path: String, _ body: [String: Any]) async throws -> Any? {
        guard WritePolicy.allowsPost(service, path) else { throw OxError.forbidden(path) }
        return try await request(service, path, .post, body: body, timeout: 6).data
    }
    public func subscribe(_ service: Service, _ path: String, recursive: Bool = false) async throws {
        _ = try await request(service, path, .subscribe, body: nil, recursive: recursive)
    }

    // MARK: Plumbing

    /// Reads and writes are safe to repeat, so a lost answer gets a second try. Posts are not repeated.
    private func request(_ service: Service, _ path: String, _ action: Action, body: Any?, recursive: Bool = false, timeout: Double = 1.5) async throws -> Incoming {
        // Loading a preset or saving over one twice gives the same result; creating, renaming and deleting don't.
        let repeatable = action != .post || path == WritePolicy.presetLoad || path == WritePolicy.presets + "/save"
        return try await Self.persist(tries: repeatable ? 6 : 1, note: { Log.add("\(action) \(service) \(path): \($0)") }) {
            try await self.requestOnce(service, path, action, body: body, recursive: recursive, timeout: timeout)
        }
    }

    /// Errors the pedal gives now and then for a command that is fine.
    static let passing: Set<String> = ["device.database_error"]

    /// Repeats `work` after a passing error, waiting a little longer each time.
    static func persist<T>(tries: Int, pause: Double = 0.12, note: (String) -> Void, _ work: () async throws -> T) async throws -> T {
        var n = 1
        while true {
            do {
                let result = try await work()
                if n > 1 { note("worked on try \(n)") }
                return result
            } catch OxError.pedal(let e) {
                note("\(e), try \(n) of \(tries)")
                guard passing.contains(e), n < tries else { throw OxError.pedal(e) }
                try await Task.sleep(for: .seconds(pause * Double(n)))
                n += 1
            }
        }
    }

    private func requestOnce(_ service: Service, _ path: String, _ action: Action, body: Any?, recursive: Bool, timeout: Double) async throws -> Incoming {
        let route = Route(port: service.rawValue, path: path)
        do {
            let reply = try await send(route, action, body: body, recursive: recursive, timeout: timeout)
            if reply.gateway != Gateway.unknownPath.rawValue { return reply }
            forget(route) // the pedal no longer knows our number for this path
        } catch OxError.timeout where action != .post {
            trace("retrying \(action) \(path.suffix(50))")
        }
        return try await send(route, action, body: body, recursive: recursive, timeout: timeout)
    }

    private func forget(_ route: Route) { queue.sync { if let id = ids.removeValue(forKey: route) { routes[id] = nil } } }

    private func send(_ route: Route, _ action: Action, body: Any?, recursive: Bool, timeout: Double) async throws -> Incoming {
        let path = route.path, id = try await pathID(route)
        let reply = try await exchange(path, timeout) { message in
            var w = ProtoWriter()
            w.message(1) { $0.number(2, id) }
            w.message(2) {
                if action == .get { $0.number(3, 1); $0.number(6, 1) }
                if recursive { $0.number(8, 1) }
                if action == .set { $0.string(10, "set_command") }
                $0.string(11, message)
            }
            w.number(3, action.rawValue)
            if let body { w.string(4, Self.json(body)) }
            return w
        }
        if let e = reply.error, !e.isEmpty { throw OxError.pedal(e) }
        return reply
    }

    private func gateway(_ command: Gateway, _ body: [String: Any], timeout: Double = 3) async throws -> Incoming {
        let reply = try await exchange("connection", timeout) { message in
            var w = ProtoWriter()
            w.message(1) { $0.message(1) { $0.string(2, "/") } }
            w.message(2) { $0.string(11, message) }
            w.number(3, Action.post.rawValue)
            w.string(4, Self.json(body))
            w.number(5, command.rawValue)
            return w
        }
        if let e = reply.error, !e.isEmpty { throw OxError.pedal(e) }
        return reply
    }

    private func pathID(_ route: Route) async throws -> UInt64 {
        if let known = queue.sync(execute: { ids[route] }) { return known }
        let reply = try await gateway(.registerPath, ["path": route.path, "port": route.port])
        guard let id = (reply.data as? [String: Any])?["pathId"] as? UInt64, id != 0 else { throw OxError.unexpected("registering \(route.path)") }
        queue.sync { ids[route] = id; routes[id] = route }
        return id
    }

    private func exchange(_ label: String, _ timeout: Double, _ build: @escaping (String) -> ProtoWriter) async throws -> Incoming {
        try await withCheckedThrowingContinuation { c in
            queue.async { [self] in
                guard !ended else { return c.resume(throwing: OxError.disconnected) }
                counter += 1
                let id = "\(clientID):\(session):\(counter)"
                var frame = ProtoWriter()
                frame.data(1, Array(clientID.utf8))
                frame.data(2, build(id).bytes)
                waiters[id] = Waiter(continuation: c, label: label)
                do { try port.write(Cobs.encode(frame.bytes)) } catch {
                    waiters.removeValue(forKey: id)?.continuation.resume(throwing: error); return
                }
                queue.asyncAfter(deadline: .now() + timeout) { [self] in
                    guard let w = waiters.removeValue(forKey: id) else { return }
                    trace("timeout \(label) waiting \(waiters.count)")
                    w.continuation.resume(throwing: OxError.timeout(label))
                }
            }
        }
    }

    private static func json(_ value: Any) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes]) else { return "null" }
        return String(decoding: d, as: UTF8.self)
    }

    private static let tracing = ProcessInfo.processInfo.environment["OX_DEBUG"] != nil
    private func trace(_ text: @autoclosure () -> String) {
        if Self.tracing { FileHandle.standardError.write(Data("[ox] \(text())\n".utf8)) }
    }

    private func receive(_ raw: [UInt8]) {
        guard let payload = try? Cobs.decode(raw) else { damagedFrames += 1; trace("damaged frame \(raw.count) bytes"); return }
        if payload.isEmpty { handshake?.resume(); handshake = nil; return }
        let parsed: Incoming?
        do { parsed = try Incoming(payload, for: Array(clientID.utf8)) } catch { damagedFrames += 1; trace("unreadable message \(payload.count) bytes"); return }
        guard let m = parsed else { foreignFrames += 1; return }
        if m.gateway == 3 || !(m.error ?? "").isEmpty { trace("gateway \(m.gateway) error \(m.error ?? "-") data \(m.data ?? "-") answered \(m.messageID != nil)") }
        if let id = m.messageID, let w = waiters.removeValue(forKey: id) { w.continuation.resume(returning: m); return }
        if m.gateway == Gateway.unknownPath.rawValue {
            if let id = (m.data as? [String: Any])?["pathId"] as? UInt64, let r = routes.removeValue(forKey: id) { ids[r] = nil }
            return
        }
        guard m.gateway == 0, let id = m.pathID else { return }
        if let r = routes[id] { publish(r, m); return }
        // A notification for a path the pedal numbered itself: ask for its name once.
        let first = unresolved[id] == nil
        unresolved[id, default: []].append(m)
        guard first else { return }
        Task { [weak self] in
            guard let self else { return }
            let d = try? await self.gateway(.lookupPath, ["pathId": id]).data as? [String: Any]
            self.queue.async {
                let held = self.unresolved.removeValue(forKey: id) ?? []
                guard let p = d?["path"] as? String, let n = d?["port"] as? Int else { return }
                let r = Route(port: n, path: p)
                self.routes[id] = r
                held.forEach { self.publish(r, $0) }
            }
        }
    }

    private func publish(_ route: Route, _ m: Incoming) {
        if let many = expandMulti(m.data) { many.forEach { onChange?(route.port, $0.0, $0.1) } }
        else { onChange?(route.port, route.path, m.data) }
    }

    private func finish() {
        guard !ended else { return }
        ended = true
        handshake?.resume(throwing: OxError.disconnected); handshake = nil
        let all = waiters; waiters = [:]
        all.values.forEach { $0.continuation.resume(throwing: OxError.disconnected) }
        onDisconnect?()
    }
}

/// What the pedal refused, in ~/Library/Logs/OX Stomp.log. Only commands and errors, no settings.
public enum Log {
    private static let queue = DispatchQueue(label: "ox.log")
    static let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/OX Stomp.log")
    public static func add(_ text: String) {
        let line = "\(Date().ISO8601Format()) \(text)\n"
        queue.async {
            let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
            if size < 500_000, let h = try? FileHandle(forWritingTo: file) { _ = try? h.seekToEnd(); try? h.write(contentsOf: Data(line.utf8)); try? h.close() }
            else { try? Data(line.utf8).write(to: file) } // new, or grown too long
        }
    }
}

extension OxClient {
    /// The rest of the self-checks: how passing errors are retried.
    public static func retryCheck() async -> [String] {
        var bad: [String] = []
        func run(_ error: String, failures: Int, tries: Int) async -> (calls: Int, ok: Bool) {
            var calls = 0
            do { try await persist(tries: tries, pause: 0.001, note: { _ in }) { () async throws -> Void in calls += 1; if calls <= failures { throw OxError.pedal(error) } } } catch { return (calls, false) }
            return (calls, true)
        }
        if await run("device.database_error", failures: 2, tries: 4) != (3, true) { bad.append("passing error is retried") }
        if await run("device.database_error", failures: 9, tries: 4) != (4, false) { bad.append("retries end") }
        if await run("device.database_error", failures: 1, tries: 1) != (1, false) { bad.append("no retry when creating a preset") }
        if await run("uasrv.invalid_value", failures: 1, tries: 4) != (1, false) { bad.append("real refusals aren't retried") }
        return bad
    }

    /// Self-checks that need no pedal. Returns the failures.
    public static func selfCheck() -> [String] {
        var bad: [String] = []
        func expect(_ ok: Bool, _ what: String) { if !ok { bad.append(what) } }
        expect(Cobs.encode([]) == [0, 2, 1, 0], "empty frame is the handshake")
        for n in [1, 5, 252, 253, 254, 255, 506, 600, 5000] {
            let x = (0..<n).map { _ in UInt8.random(in: 0...255) }, f = Cobs.encode(x)
            expect((try? Cobs.decode(Array(f[1..<(f.count - 1)]))) == x, "COBS round trip \(n)")
            var broken = Array(f[1..<(f.count - 1)]); broken[broken.count - 1] ^= 0x15
            expect((try? Cobs.decode(broken)) == nil, "damaged frame detected \(n)")
        }
        let multi: [String: Any] = ["data": [7, "x"], "string": ["a", "b", "c"], "name": [0, 1, 2], "parent": [0, 0, 0], "path": [1, 2]]
        expect(expandMulti(multi)?.map(\.0) == ["/a/b", "/a/c"], "multi expansion")
        for p in ["/software/system/reboot", "/software/system/update/task", "/software/api2/register_pedal"] {
            for s in [Service.panel, .engine, .mixer, .system] { expect(!WritePolicy.allowsSet(s, p) && !WritePolicy.allowsPost(s, p), "blocked \(p)") }
        }
        for c in ["save", "save_as", "delete", "rename", "load"] { expect(WritePolicy.allowsPost(.engine, "/presets/devices/ox-stomp/" + c) && !WritePolicy.allowsPost(.panel, "/presets/devices/ox-stomp/" + c), "allowed preset \(c)") }
        expect(isSafePresetName("000000_Ñandú 2_cab1_mic0_mic1") && !["", "../x", "a/b", "a\\b", ".x", "a\nb"].contains(where: isSafePresetName), "preset names")
        for c in ["delete_folder", "delete_modified", "import", "export", "move", "new_folder", "save_modified", "save_control_map"] { expect(!WritePolicy.allowsPost(.engine, "/presets/devices/ox-stomp/" + c), "blocked preset \(c)") }
        expect(!WritePolicy.allowsSet(.panel, "/panel/emperor_state/registration_updated"), "blocked registration flag")
        expect(WritePolicy.allowsSet(.panel, "/panel/emperor_state/bypassed"), "bypass allowed")
        expect(WritePolicy.allowsSet(.engine, "/devices/d/buses/b/controls/solo/normalized_value") && !WritePolicy.allowsSet(.mixer, "/mixers/a/buses/b/controls/solo/normalized_value"), "solo")
        expect(!WritePolicy.allowsSet(.mixer, "/mixers/a/buses/b/effects/effect_1/controls/meter/normalized_value"), "internal mixer is read-only")
        let rig = "/panel/emperor_state/rig_uid_6", slot = "/panel/emperor_state/rig_D_index"
        expect(WritePolicy.allowsSet(.panel, rig) && WritePolicy.allowsSet(.panel, slot) && !WritePolicy.allowsSet(.panel, "/panel/emperor_state/rig_uid_7"), "rig assignment allowed")
        expect(WritePolicy.allowsValue(rig, String(repeating: "a1", count: 16)) && !WritePolicy.allowsValue(rig, "nope") && !WritePolicy.allowsValue(rig, 3), "rig ids")
        expect(WritePolicy.allowsValue(slot, 5) && !WritePolicy.allowsValue(slot, 6) && !WritePolicy.allowsValue(slot, -1) && !WritePolicy.allowsValue(slot, "a"), "rig positions")
        return bad
    }
}
