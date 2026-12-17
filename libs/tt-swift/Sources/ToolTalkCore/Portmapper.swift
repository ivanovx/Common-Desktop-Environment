// Client of the local rpcbind: PMAP v2 over TCP for look-ups, RPCB v3 over
// the daemon's local socket for registration. In its default secure mode
// rpcbind accepts SET/UNSET from an ordinary user only over that socket,
// because it takes the owner from the socket credentials.

import Foundation

public enum Portmapper {
    public static let program: UInt32 = 100000
    public static let tcp: UInt32 = 6
    public static let udp: UInt32 = 17

    private static func exchange(_ socket: StreamSocket, version: UInt32, _ procedure: UInt32,
                                 _ arguments: [UInt8]) throws -> UInt32 {
        let xid = UInt32.random(in: 1...UInt32.max)
        let call = RPCCall(xid: xid, program: program, version: version, procedure: procedure)
        try socket.writeRecord(call.encode(arguments: arguments))
        guard let reply = try RPCRecord.read(from: socket) else { throw SocketError(message: "rpcbind closed") }
        var r = XDRReader(Array(try RPCReply.results(reply, xid: xid)))
        return try r.uint()
    }

    private static func pmap(_ procedure: UInt32, _ args: [UInt32], host: String = "127.0.0.1") throws -> UInt32 {
        let socket = try StreamSocket.connectTCP(host: host, port: 111)
        defer { socket.close() }
        var w = XDRWriter()
        for value in args { w.uint(value) }
        return try exchange(socket, version: 2, procedure, w.bytes)
    }

    private static func rpcb(_ procedure: UInt32, program target: UInt32, version: UInt32, address: String) throws -> Bool {
        var failure: Error = SocketError(message: "no rpcbind socket")
        for path in ["/run/rpcbind.sock", "/var/run/rpcbind.sock"] {
            do {
                let socket = try StreamSocket.connectUnix(path: path)
                defer { socket.close() }
                var w = XDRWriter()
                w.uint(target)
                w.uint(version)
                for text in ["tcp", address, String(getuid())] { w.opaque(Array(text.utf8)) }
                return try exchange(socket, version: 3, procedure, w.bytes) != 0
            } catch { failure = error }
        }
        throw failure
    }

    public static func port(program: UInt32, version: UInt32, protocol proto: UInt32 = tcp,
                            host: String = "127.0.0.1") throws -> UInt16 {
        UInt16(truncatingIfNeeded: try pmap(3, [program, version, proto, 0], host: host))
    }

    public static func set(program: UInt32, version: UInt32, port: UInt16) throws -> Bool {
        if let done = try? rpcb(1, program: program, version: version,
                                address: "0.0.0.0.\(port >> 8).\(port & 0xff)") { return done }
        return try pmap(1, [program, version, tcp, UInt32(port)]) != 0
    }

    @discardableResult
    public static func unset(program: UInt32, version: UInt32) -> Bool {
        if let done = try? rpcb(2, program: program, version: version, address: "") { return done }
        return ((try? pmap(2, [program, version, 0, 0])) ?? 0) != 0
    }

    /// `gettransient`: claims the first free number upward from 0x4fffffff.
    public static func registerTransient(version: UInt32, port: UInt16, attempts: UInt32 = 50) throws -> UInt32 {
        for program in UInt32(0x4fff_ffff)...(0x4fff_ffff + attempts) {
            // A refused look-up means there is no portmapper at all.
            guard try self.port(program: program, version: version, protocol: udp) == 0,
                  try self.port(program: program, version: version) == 0 else { continue }
            guard try set(program: program, version: version, port: port) else { continue }
            if version != 1 { _ = try? set(program: program, version: 1, port: port) }
            return program
        }
        throw SocketError(message: "no free transient RPC program number")
    }
}
