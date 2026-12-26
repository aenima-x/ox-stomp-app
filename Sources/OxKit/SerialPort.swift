import Foundation
import IOKit
import IOKit.serial

public enum OxUSB {
    public static let vendorID = 0x2B5A, productID = 0x0038

    /// Path of the pedal's serial port, or nil when it is not plugged in.
    public static func findPort() -> String? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOSerialBSDServiceValue), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func parent(_ key: String) -> Int? {
                IORegistryEntrySearchCFProperty(service, kIOServicePlane, key as CFString, nil,
                                                IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? Int
            }
            if parent("idVendor") == vendorID, parent("idProduct") == productID,
               let path = IORegistryEntryCreateCFProperty(service, kIOCalloutDeviceKey as CFString, nil, 0)?.takeRetainedValue() as? String {
                return path
            }
        }
        return nil
    }
}

final class SerialPort: @unchecked Sendable {
    private let fd: Int32
    private let lock = NSLock()
    private var closed = false

    init(path: String) throws {
        fd = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else { throw OxError.cannotOpen(errno) }
        var t = termios()
        tcgetattr(fd, &t)
        cfmakeraw(&t)
        t.c_cflag |= tcflag_t(CREAD | CLOCAL)
        cfsetspeed(&t, speed_t(B115200))
        guard tcsetattr(fd, TCSANOW, &t) == 0 else { let e = errno; Darwin.close(fd); throw OxError.cannotOpen(e) }
        _ = ioctl(fd, 0x2000_740d) // TIOCEXCL: two readers would steal each other's bytes
        tcflush(fd, TCIOFLUSH)
    }

    /// Delivers every frame found between zero delimiters until the port goes away.
    func startReading(frame: @escaping ([UInt8]) -> Void, ended: @escaping () -> Void) {
        let thread = Thread { [self] in
            var chunk = [UInt8](repeating: 0, count: 65536), pending: [UInt8] = []
            while !isClosed {
                var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                let ready = poll(&p, 1, 200)
                if ready == 0 || (ready < 0 && errno == EINTR) { continue }
                if ready < 0 || p.revents & Int16(POLLNVAL) != 0 { break }
                let n = read(fd, &chunk, chunk.count)
                if n < 0, errno == EAGAIN || errno == EINTR { continue }
                if n <= 0 { break }
                for b in chunk[..<n] {
                    if b != 0 { pending.append(b) } else if !pending.isEmpty { frame(pending); pending.removeAll(keepingCapacity: true) }
                }
            }
            lock.lock(); closed = true; lock.unlock()
            Darwin.close(fd) // only this thread closes, so the descriptor is never reused under a read
            ended()
        }
        thread.name = "ox.serial"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    private var isClosed: Bool { lock.lock(); defer { lock.unlock() }; return closed }
    func close() { lock.lock(); closed = true; lock.unlock() }

    func write(_ bytes: [UInt8]) throws {
        lock.lock(); defer { lock.unlock() }
        guard !closed else { throw OxError.disconnected }
        var sent = 0
        while sent < bytes.count {
            let n = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress! + sent, bytes.count - sent) }
            if n > 0 { sent += n; continue }
            guard errno == EAGAIN || errno == EINTR else { throw OxError.disconnected }
            var p = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            guard poll(&p, 1, 1000) > 0 else { throw OxError.timeout("write") }
        }
    }
}
