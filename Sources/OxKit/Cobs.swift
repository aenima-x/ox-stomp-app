import Foundation

/// COBS framing with a CRC-7 per 253-byte block, as used on the pedal's serial port.
public enum Cobs {
    public enum Failure: Error { case crc, framing }

    private static let table: [UInt8] = (0..<256).map { i in
        var c = i
        if c & 0x80 != 0 { c ^= 0x89 }
        for _ in 0..<7 {
            c <<= 1
            if c & 0x80 != 0 { c ^= 0x89 }
        }
        return UInt8(c & 0x7f)
    }

    static func crc7<S: Sequence>(_ bytes: S) -> UInt8 where S.Element == UInt8 {
        bytes.reduce(0) { table[Int(($1) ^ ($0 << 1))] }
    }

    /// Returns a complete frame, including both zero delimiters.
    public static func encode(_ payload: [UInt8]) -> [UInt8] {
        var out: [UInt8] = [0]
        var start = 0
        repeat {
            let chunk = payload[start..<min(start + 253, payload.count)]
            let block = Array(chunk) + [crc7(chunk) + 1]
            for segment in block.split(separator: 0, omittingEmptySubsequences: false) {
                out.append(UInt8(segment.count + 1))
                out += segment
            }
            start += 253
        } while start < payload.count
        out.append(0)
        return out
    }

    /// Decodes the bytes between two delimiters.
    public static func decode(_ frame: [UInt8]) throws -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(frame.count)
        var start = 0
        while start < frame.count {
            let block = frame[start..<min(start + 255, frame.count)]
            var data: [UInt8] = []
            var i = block.startIndex
            while i < block.endIndex {
                let next = i + Int(block[i])
                guard next > i, next <= block.endIndex else { throw Failure.framing }
                data += block[(i + 1)..<next]
                i = next
                if i < block.endIndex { data.append(0) }
            }
            guard let check = data.popLast(), check == crc7(data) + 1 else { throw Failure.crc }
            out += data
            start += 255
        }
        return out
    }
}
