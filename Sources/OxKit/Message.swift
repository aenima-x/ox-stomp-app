import Compression
import Foundation

enum Action: UInt64 { case get = 1, set = 2, post = 3, subscribe = 4, unsubscribe = 5 }
enum Gateway: UInt64 { case registerPath = 1, lookupPath = 2, unknownPath = 3, capabilities = 4, disconnect = 5 }

/// The small subset of Protobuf needed to talk to the pedal.
struct ProtoWriter {
    private(set) var bytes: [UInt8] = []

    private mutating func varint(_ value: UInt64) {
        var v = value
        while v >= 0x80 { bytes.append(UInt8(v & 0x7f) | 0x80); v >>= 7 }
        bytes.append(UInt8(v))
    }
    mutating func number(_ field: UInt64, _ value: UInt64) {
        guard value != 0 else { return }
        varint(field << 3); varint(value)
    }
    mutating func data(_ field: UInt64, _ value: [UInt8]) {
        varint(field << 3 | 2); varint(UInt64(value.count)); bytes += value
    }
    mutating func message(_ field: UInt64, _ build: (inout ProtoWriter) -> Void) {
        var inner = ProtoWriter(); build(&inner); data(field, inner.bytes)
    }
    mutating func string(_ field: UInt64, _ value: String) {
        message(field) { $0.data(1, Array(value.utf8)) }
    }
}

struct ProtoReader {
    enum Failure: Error { case malformed }
    var numbers: [UInt64: UInt64] = [:]
    var blobs: [UInt64: [UInt8]] = [:]

    init(_ bytes: [UInt8]) throws {
        var i = 0
        func varint() throws -> UInt64 {
            var value: UInt64 = 0, shift: UInt64 = 0
            while true {
                guard i < bytes.count, shift < 64 else { throw Failure.malformed }
                let b = bytes[i]; i += 1
                value |= UInt64(b & 0x7f) << shift
                if b < 0x80 { return value }
                shift += 7
            }
        }
        while i < bytes.count {
            let key = try varint()
            switch key & 7 {
            case 0: numbers[key >> 3] = try varint()
            case 2:
                let n = try varint()
                guard n <= UInt64(bytes.count - i) else { throw Failure.malformed }
                blobs[key >> 3] = Array(bytes[i..<(i + Int(n))]); i += Int(n)
            default: throw Failure.malformed
            }
        }
    }
    func nested(_ field: UInt64) throws -> ProtoReader { try ProtoReader(blobs[field] ?? []) }

    /// A string is either literal (1) or a zlib blob (2) with its original size.
    func text(_ field: UInt64) throws -> String? {
        guard let raw = blobs[field] else { return nil }
        let m = try ProtoReader(raw)
        guard let packed = m.blobs[2] else { return String(decoding: m.blobs[1] ?? [], as: UTF8.self) }
        let z = try ProtoReader(packed)
        guard let body = z.blobs[2], let size = z.numbers[1], body.count > 6, size < 16_000_000 else { throw Failure.malformed }
        var out = [UInt8](repeating: 0, count: Int(size))
        let n = body.withUnsafeBufferPointer { src in // skip the 2-byte zlib header
            compression_decode_buffer(&out, out.count, src.baseAddress! + 2, src.count - 2, nil, COMPRESSION_ZLIB)
        }
        guard n == out.count else { throw Failure.malformed }
        return String(decoding: out, as: UTF8.self)
    }
}

struct Incoming {
    var pathID: UInt64?
    var messageID: String?
    var gateway: UInt64
    var data: Any?
    var error: String?

    /// Returns nil for messages addressed to another client. The pedal keeps serving connections
    /// that vanished, and their path numbers mean something else than ours.
    init?(_ payload: [UInt8], for client: [UInt8]) throws {
        let frame = try ProtoReader(payload)
        guard frame.blobs[1] == client else { return nil }
        let packet = try frame.nested(3)
        pathID = try packet.nested(1).numbers[2]
        messageID = try packet.nested(2).text(11)
        gateway = packet.numbers[4] ?? 0
        error = try packet.text(5)
        if let json = try packet.text(3), !json.isEmpty {
            data = try JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed)
        }
    }
}

/// Expands the pedal's compact "multi" notification into (path, value) pairs.
func expandMulti(_ data: Any?) -> [(String, Any)]? {
    guard let d = data as? [String: Any], let values = d["data"] as? [Any], let strings = d["string"] as? [String],
          let names = d["name"] as? [Int], let parents = d["parent"] as? [Int], let paths = d["path"] as? [Int]
    else { return nil }
    func path(_ start: Int) -> String? {
        var i = start, parts: [String] = []
        while parts.count < 32 {
            guard names.indices.contains(i), parents.indices.contains(i), strings.indices.contains(names[i]) else { return nil }
            parts.append(strings[names[i]])
            if parents[i] == i { return "/" + parts.reversed().joined(separator: "/") }
            i = parents[i]
        }
        return nil
    }
    return zip(paths, values).compactMap { p, v in path(p).map { ($0, v) } }
}
