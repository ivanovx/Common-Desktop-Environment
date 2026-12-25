// The little of the X11 protocol a session needs: root window string
// properties, the server grab around "is a session running?", and noticing
// that the X server went away (lib/mp/mp_desktop.C). Spoken directly over the
// display socket, so no Xlib is required.

import Foundation

public final class X11Desktop: @unchecked Sendable {
    public let displayName: String
    private let socket: StreamSocket
    private var root: UInt32 = 0
    private let lock = NSLock()

    private static let stringAtom: UInt32 = 31

    private struct Writer {
        var bytes: [UInt8] = []
        mutating func u8(_ v: Int) { bytes.append(UInt8(truncatingIfNeeded: v)) }
        mutating func u16(_ v: Int) { u8(v); u8(v >> 8) }
        mutating func u32(_ v: UInt32) { for s in stride(from: 0, to: 32, by: 8) { u8(Int(v >> UInt32(s))) } }
        mutating func data(_ d: [UInt8]) {
            bytes += d
            while bytes.count % 4 != 0 { bytes.append(0) }
        }
    }

    private static func u16(_ b: [UInt8], _ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
    private static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }

    public init(display: String) throws {
        displayName = display
        guard let colon = display.lastIndex(of: ":") else { throw SocketError(message: "bad display \(display)") }
        let host = String(display[..<colon])
        let numbers = display[display.index(after: colon)...].split(separator: ".")
        guard let first = numbers.first, let number = Int(first) else { throw SocketError(message: "bad display \(display)") }
        let screen = numbers.count > 1 ? Int(numbers[1]) ?? 0 : 0
        if host.isEmpty || host == "unix" {
            // As Xlib on Linux: the abstract socket, the file, then TCP.
            let path = "/tmp/.X11-unix/X\(number)"
            if let s = try? StreamSocket.connectUnix(path: path, abstract: true) {
                socket = s
            } else if let s = try? StreamSocket.connectUnix(path: path) {
                socket = s
            } else {
                socket = try StreamSocket.connectTCP(host: "127.0.0.1", port: UInt16(6000 + number))
            }
        } else {
            socket = try StreamSocket.connectTCP(host: LocalHost.address(of: host) ?? host, port: UInt16(6000 + number))
        }

        let cookie = Self.cookie(host: host, number: number)
        var w = Writer()
        w.u8(0x6c); w.u8(0)
        w.u16(11); w.u16(0)
        let name = cookie == nil ? [] : Array("MIT-MAGIC-COOKIE-1".utf8)
        w.u16(name.count); w.u16(cookie?.count ?? 0); w.u16(0)
        w.data(name)
        w.data(cookie ?? [])
        try socket.write(w.bytes)
        guard let head = try socket.read(exactly: 8),
              let body = try socket.read(exactly: Self.u16(head, 6) * 4) else {
            throw SocketError(message: "X server closed the connection")
        }
        guard head[0] == 1, body.count >= 32 else { throw SocketError(message: "X server refused the connection") }
        // Skip the vendor string and pixmap formats, then walk to our screen.
        var offset = 32 + (Self.u16(body, 16) + 3) / 4 * 4 + Int(body[21]) * 8
        for index in 0..<Int(body[20]) {
            guard offset + 40 <= body.count else { break }
            if index == 0 || index == screen { root = Self.u32(body, offset) }
            if index == screen { break }
            let depths = Int(body[offset + 39])
            offset += 40
            for _ in 0..<depths where offset + 8 <= body.count { offset += 8 + Self.u16(body, offset + 2) * 24 }
        }
        guard root != 0 else { throw SocketError(message: "no root window") }
    }

    /// Reads the cookie for a display from the X authority file.
    private static func cookie(host: String, number: Int) -> [UInt8]? {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["XAUTHORITY"] ?? env["HOME"].map({ $0 + "/.Xauthority" }),
              let data = FileManager.default.contents(atPath: path) else { return nil }
        let b = [UInt8](data)
        var i = 0
        func field() -> [UInt8]? {
            guard i + 2 <= b.count else { return nil }
            let n = Int(b[i]) << 8 | Int(b[i + 1])
            guard i + 2 + n <= b.count else { return nil }
            defer { i += 2 + n }
            return Array(b[(i + 2)..<(i + 2 + n)])
        }
        let wanted = Array((host.isEmpty || host == "unix" ? LocalHost.name : host).utf8)
        var fallback: [UInt8]?
        while i + 2 <= b.count {
            i += 2 // family
            guard let address = field(), let display = field(), let name = field(), let value = field() else { break }
            guard name == Array("MIT-MAGIC-COOKIE-1".utf8),
                  display.isEmpty || display == Array(String(number).utf8) else { continue }
            if address == wanted { return value }
            fallback = fallback ?? value
        }
        return fallback
    }

    // MARK: requests

    private func request(_ opcode: Int, _ detail: Int, _ build: (inout Writer) -> Void) throws {
        var body = Writer()
        build(&body)
        var w = Writer()
        w.u8(opcode); w.u8(detail); w.u16(1 + body.bytes.count / 4)
        try socket.write(w.bytes + body.bytes)
    }

    private func reply() throws -> [UInt8] {
        while true {
            guard var packet = try socket.read(exactly: 32) else { throw SocketError(message: "X server closed") }
            if packet[0] == 0 { throw SocketError(message: "X error \(packet[1])") }
            guard packet[0] == 1 else { continue } // an event
            let extra = Int(Self.u32(packet, 4)) * 4
            if extra > 0, let rest = try socket.read(exactly: extra) { packet += rest }
            return packet
        }
    }

    private func atom(_ name: String) throws -> UInt32 {
        let bytes = Array(name.utf8)
        try request(16, 0) { $0.u16(bytes.count); $0.u16(0); $0.data(bytes) }
        return Self.u32(try reply(), 8)
    }

    public func property(_ name: String) throws -> String? {
        lock.lock(); defer { lock.unlock() }
        let property = try atom(name)
        try request(20, 0) {
            $0.u32(root); $0.u32(property); $0.u32(Self.stringAtom); $0.u32(0); $0.u32(1024)
        }
        let r = try reply()
        let count = Int(Self.u32(r, 16))
        guard r[1] == 8, count > 0, 32 + count <= r.count else { return nil }
        let bytes = r[32..<(32 + count)].prefix { $0 != 0 }
        return String(decoding: bytes, as: UTF8.self)
    }

    public func setProperty(_ name: String, _ value: String) throws {
        lock.lock(); defer { lock.unlock() }
        let property = try atom(name)
        let bytes = Array(value.utf8)
        try request(18, 0) {
            $0.u32(root); $0.u32(property); $0.u32(Self.stringAtom); $0.u32(8)
            $0.u32(UInt32(bytes.count)); $0.data(bytes)
        }
        _ = try atom(name) // a round trip: the property is in place on return
    }

    /// Removes the property if it still holds `value`.
    public func deleteProperty(_ name: String, ifEqual value: String) {
        guard (try? property(name)) == value else { return }
        lock.lock(); defer { lock.unlock() }
        guard let property = try? atom(name) else { return }
        try? request(19, 0) { $0.u32(root); $0.u32(property) }
        _ = try? atom(name)
    }

    public func withGrab<T>(_ body: () throws -> T) throws -> T {
        lock.lock(); try request(36, 0) { _ in }; lock.unlock()
        defer {
            lock.lock(); try? request(37, 0) { _ in }; _ = try? atom("STRING"); lock.unlock()
        }
        return try body()
    }

    /// Blocks until the X server closes the connection. Nothing else may use
    /// the desktop concurrently except to shut it down.
    public func waitForServerExit() {
        while let data = try? socket.readSome(), !data.isEmpty {}
    }

    /// The address of the session advertised on this display.
    public func advertisedSession() -> String? {
        for name in [TtProtocol.cdeXatomName, TtProtocol.xatomName] {
            if let value = try? property(name), !value.isEmpty { return value }
        }
        return nil
    }
}

/// `_Tt_session::find_advertised_address`: environment first, then the display.
public enum TtSessionDiscovery {
    public static func environmentAddress() -> String? {
        let env = ProcessInfo.processInfo.environment
        for name in [TtProtocol.cdeXatomName, TtProtocol.xatomName] {
            if let value = env[name], !value.isEmpty { return value }
        }
        return nil
    }

    public static func address(display: String?) -> String? {
        guard let display, !display.isEmpty, let desktop = try? X11Desktop(display: display) else { return nil }
        return desktop.advertisedSession()
    }
}
