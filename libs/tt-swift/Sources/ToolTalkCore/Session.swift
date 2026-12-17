// Session addressing (lib/mp/mp_session.C), the portmapper client used to
// register / find the session's transient RPC program, and the ICE
// authority file that holds the session cookie (lib/mp/mp_auth.C).

#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif
import Foundation

/// `_Tt_auth_level`.
public enum TtAuthLevel: Int32, Sendable {
    case unix = 0
    case iceAuth = 1
    case des = 2
    case none = 3
}

/// The advertised address string,
/// `"01 <pid> <program> 1 <auth> <uid> <host> <rpcversion>"`.
public struct TtSessionAddress: Hashable, Sendable {
    public var pid: Int
    public var program: UInt32
    public var authLevel: TtAuthLevel
    public var uid: UInt32
    public var host: String
    public var rpcVersion: Int32

    public init(pid: Int, program: UInt32, authLevel: TtAuthLevel, uid: UInt32, host: String,
                rpcVersion: Int32 = TtProtocol.rpcVersion) {
        self.pid = pid
        self.program = program
        self.authLevel = authLevel
        self.uid = uid
        self.host = host
        self.rpcVersion = rpcVersion
    }

    public var string: String {
        String(format: "%02d ", TtProtocol.xatomVersion)
            + "\(pid) \(Int32(bitPattern: program)) 1 \(authLevel.rawValue) \(uid) \(host.prefix(16)) \(rpcVersion)"
    }

    public init?(parsing text: String) {
        let fields = text.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map(String.init)
        guard fields.count >= 7, Int(fields[0]) == TtProtocol.xatomVersion,
              let pid = Int(fields[1]), let program = Int64(fields[2]) else { return nil }
        self.pid = pid
        self.program = UInt32(truncatingIfNeeded: program)
        if fields.count >= 8, let auth = Int32(fields[4]), let uid = UInt32(fields[5]), let version = Int32(fields[7]) {
            authLevel = TtAuthLevel(rawValue: auth) ?? .unix
            self.uid = uid
            host = fields[6]
            rpcVersion = version
        } else if let version = Int32(fields[3]), let auth = Int32(fields[4]), let uid = UInt32(fields[5]) {
            // fcs1 format without the trailing version.
            authLevel = TtAuthLevel(rawValue: auth) ?? .unix
            self.uid = uid
            host = fields[6]
            rpcVersion = version == 0 ? 1 : 1
        } else {
            return nil
        }
    }

    /// Network id of the authority entry (`_Tt_auth::set_sessionid`).
    public var authNetworkID: String {
        "\(Int32(bitPattern: program))/\(authLevel.rawValue)/\(host)/\(rpcVersion)"
    }
}

public enum TtSessionNaming {
    /// `_Tt_desktop::session_name`: `"X <host address> <display number>"`.
    public static func xSessionID(display: String) -> String? {
        guard let colon = display.firstIndex(of: ":") else { return nil }
        let hostPart = String(display[..<colon])
        var rest = display[display.index(after: colon)...]
        if rest.first == ":" { rest = rest.dropFirst() }
        let number = Int(rest.prefix { $0.isNumber }) ?? 0
        let host: String
        if hostPart.isEmpty || hostPart == "unix" {
            host = LocalHost.address
        } else {
            host = LocalHost.address(of: hostPart) ?? hostPart
        }
        return "X \(host) \(number)"
    }

    /// `_Tt_session::local_socket_name`.
    public static func unixSocketPath(sessionID: String) -> String {
        "/tmp/.TT" + sessionID.replacingOccurrences(of: " ", with: "_")
    }
}

/// Minimal PMAP v2 client (program 100000), spoken to the local rpcbind.
public enum Portmapper {
    public static let program: UInt32 = 100000
    public static let tcp: UInt32 = 6
    public static let udp: UInt32 = 17

    private static func call(_ procedure: UInt32, _ args: [UInt32]) throws -> UInt32 {
        let socket = try StreamSocket.connectTCP(host: "127.0.0.1", port: 111)
        defer { socket.close() }
        var w = XDRWriter()
        for value in args { w.uint(value) }
        let xid = UInt32.random(in: 1...UInt32.max)
        let credential = RPCCall.unixCredential(machine: LocalHost.name, uid: UInt32(getuid()), gid: UInt32(getgid()))
        let call = RPCCall(xid: xid, program: program, version: 2, procedure: procedure,
                           credentialFlavor: RPCAuthFlavor.unix.rawValue, credential: credential)
        try socket.writeRecord(call.encode(arguments: w.bytes))
        guard let reply = try RPCRecord.read(from: socket) else { throw SocketError(message: "portmapper closed") }
        var r = XDRReader(Array(try RPCReply.results(reply, xid: xid)))
        return try r.uint()
    }

    public static func port(program: UInt32, version: UInt32, protocol proto: UInt32 = tcp) throws -> UInt16 {
        UInt16(truncatingIfNeeded: try call(3, [program, version, proto, 0]))
    }

    public static func set(program: UInt32, version: UInt32, protocol proto: UInt32 = tcp, port: UInt16) throws -> Bool {
        try call(1, [program, version, proto, UInt32(port)]) != 0
    }

    @discardableResult
    public static func unset(program: UInt32, version: UInt32) -> Bool {
        (try? call(2, [program, version, 0, 0])) ?? 0 != 0
    }

    /// `gettransient`: claims the first free number at 0x4fffffff + n.
    public static func registerTransient(version: UInt32, port: UInt16, attempts: UInt32 = 50) throws -> UInt32 {
        for program in UInt32(0x4fff_ffff)...(0x4fff_ffff + attempts) {
            let udpPort = (try? self.port(program: program, version: version, protocol: udp)) ?? 0
            let tcpPort = (try? self.port(program: program, version: version, protocol: tcp)) ?? 0
            guard udpPort == 0, tcpPort == 0 else { continue }
            guard try set(program: program, version: version, port: port) else { continue }
            if version != 1 { _ = try? set(program: program, version: 1, port: port) }
            return program
        }
        throw SocketError(message: "no free transient RPC program number")
    }
}

/// The ICE authority file (`$TTAUTHORITY` or `~/.TTauthority`) holding
/// `TT` / `MIT-MAGIC-COOKIE-1` entries, in libICE's counted format.
public enum TtAuthority {
    public static let protocolName = "TT"
    public static let authName = "MIT-MAGIC-COOKIE-1"

    struct Entry {
        var protocolName: [UInt8]
        var protocolData: [UInt8]
        var networkID: [UInt8]
        var authName: [UInt8]
        var authData: [UInt8]
    }

    public static var path: String? {
        let env = ProcessInfo.processInfo.environment
        if let path = env["TTAUTHORITY"], !path.isEmpty { return path }
        return env["HOME"].map { $0 + "/.TTauthority" }
    }

    /// A cookie like `_tt_GenerateMagicCookie`: 16 bytes, never NUL.
    public static func generateCookie() -> String {
        var generator = SystemRandomNumberGenerator()
        // Printable bytes keep the cookie valid UTF-8 for String transport.
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".utf8)
        return String(decoding: (0..<16).map { _ in alphabet[Int.random(in: 0..<alphabet.count, using: &generator)] },
                      as: UTF8.self)
    }

    /// Adds or replaces the cookie for `networkID`.
    public static func store(cookie: String, networkID: String) throws {
        guard let path else { throw SocketError(message: "TTAUTHORITY and HOME are unset") }
        try withLock(path) {
            var entries = try read(path)
            entries.removeAll { matches($0, networkID) }
            entries.append(Entry(protocolName: Array(protocolName.utf8), protocolData: [],
                                 networkID: Array(networkID.utf8), authName: Array(authName.utf8),
                                 authData: Array(cookie.utf8) + [0]))
            try write(entries, to: path)
        }
    }

    public static func remove(networkID: String) {
        guard let path else { return }
        try? withLock(path) {
            var entries = try read(path)
            entries.removeAll { matches($0, networkID) }
            try write(entries, to: path)
        }
    }

    public static func cookie(networkID: String) -> String? {
        guard let path, let entries = try? read(path),
              let entry = entries.last(where: { matches($0, networkID) }) else { return nil }
        let end = entry.authData.firstIndex(of: 0) ?? entry.authData.endIndex
        return String(decoding: entry.authData[..<end], as: UTF8.self)
    }

    private static func matches(_ e: Entry, _ networkID: String) -> Bool {
        e.protocolName == Array(protocolName.utf8) && e.protocolData.isEmpty
            && e.networkID == Array(networkID.utf8) && e.authName == Array(authName.utf8)
    }

    private static func read(_ path: String) throws -> [Entry] {
        guard let data = FileManager.default.contents(atPath: path) else { return [] }
        let bytes = [UInt8](data)
        var cursor = 0
        func field() throws -> [UInt8] {
            guard cursor + 2 <= bytes.count else { throw SocketError(message: "truncated authority file") }
            let length = Int(bytes[cursor]) << 8 | Int(bytes[cursor + 1])
            cursor += 2
            guard cursor + length <= bytes.count else { throw SocketError(message: "truncated authority file") }
            defer { cursor += length }
            return Array(bytes[cursor..<(cursor + length)])
        }
        var entries: [Entry] = []
        while cursor < bytes.count {
            entries.append(Entry(protocolName: try field(), protocolData: try field(), networkID: try field(),
                                 authName: try field(), authData: try field()))
        }
        return entries
    }

    private static func write(_ entries: [Entry], to path: String) throws {
        var out: [UInt8] = []
        for e in entries {
            for f in [e.protocolName, e.protocolData, e.networkID, e.authName, e.authData] {
                out.append(UInt8(f.count >> 8)); out.append(UInt8(f.count & 0xff)); out.append(contentsOf: f)
            }
        }
        let temp = path + "-n"
        _ = unlink(temp)
        let old = umask(0o077)
        defer { umask(old) }
        guard FileManager.default.createFile(atPath: temp, contents: Data(out)) else {
            throw SocketError("create \(temp)")
        }
        guard rename(temp, path) == 0 else { throw SocketError("rename \(temp)") }
    }

    /// libICE's lock protocol: `<file>-c` created exclusively, linked to `<file>-l`.
    private static func withLock(_ path: String, _ body: () throws -> Void) throws {
        let create = path + "-c", lock = path + "-l"
        var acquired = false
        for _ in 0..<20 {
            let fd = open(create, O_WRONLY | O_CREAT | O_EXCL, 0o600)
            if fd >= 0 {
                close(fd)
                if link(create, lock) == 0 { acquired = true; break }
                unlink(create)
            } else if let attributes = try? FileManager.default.attributesOfItem(atPath: create),
                      let modified = attributes[.modificationDate] as? Date,
                      Date().timeIntervalSince(modified) > 600 {
                unlink(create); unlink(lock)
                continue
            }
            usleep(100_000)
        }
        guard acquired else { throw SocketError(message: "timed out locking \(path)") }
        defer { unlink(lock); unlink(create) }
        try body()
    }
}
