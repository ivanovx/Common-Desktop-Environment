// Client side of the session RPC protocol (lib/mp/mp_rpc_client.C and
// _Tt_session::call), usable from several threads at once.

import Foundation

/// One connection to a ToolTalk RPC server. Calls are serialised: the
/// reference server answers a connection strictly in order.
public final class RPCConnection: @unchecked Sendable {
    public let program: UInt32
    public let version: UInt32
    private let socket: StreamSocket
    private let lock = NSLock()
    private var nextXID = UInt32.random(in: 1...0x7fff_ffff)
    private var credential: (flavor: UInt32, bytes: [UInt8]) = (0, [])
    /// Bytes put before every argument block (the session cookie).
    private var argumentPrefix: [UInt8] = []

    public init(socket: StreamSocket, program: UInt32, version: UInt32) {
        self.socket = socket
        self.program = program
        self.version = version
    }

    public static func connect(host: String, program: UInt32, version: UInt32) throws -> RPCConnection {
        let port = try Portmapper.port(program: program, version: version, host: host)
        guard port != 0 else { throw SocketError(message: "RPC program \(program) is not registered on \(host)") }
        return RPCConnection(socket: try StreamSocket.connectTCP(host: host, port: port),
                             program: program, version: version)
    }

    public func useUnixCredential() {
        credential = (RPCAuthFlavor.unix.rawValue,
                      RPCCall.unixCredential(machine: LocalHost.name, uid: UInt32(getuid()), gid: UInt32(getgid())))
    }

    public func useCookie(_ cookie: String) {
        var w = XDRWriter(version: Int32(version))
        w.ttString(cookie)
        argumentPrefix = w.bytes
    }

    public func call(_ procedure: UInt32, _ arguments: [UInt8]) throws -> [UInt8] {
        lock.lock()
        defer { lock.unlock() }
        let xid = try send(procedure, arguments)
        while true {
            guard let record = try RPCRecord.read(from: socket) else { throw SocketError(message: "RPC server closed") }
            // A one-way call can still draw an error reply; skip strangers.
            var r = XDRReader(record)
            guard try r.uint() == xid else { continue }
            return Array(try RPCReply.results(record, xid: xid))
        }
    }

    /// A batched call: the server sends no reply to it.
    public func send(oneWay procedure: UInt32, _ arguments: [UInt8]) throws {
        lock.lock()
        defer { lock.unlock() }
        _ = try send(procedure, arguments)
    }

    private func send(_ procedure: UInt32, _ arguments: [UInt8]) throws -> UInt32 {
        nextXID &+= 1
        let call = RPCCall(xid: nextXID, program: program, version: version, procedure: procedure,
                           credentialFlavor: credential.flavor, credential: credential.bytes)
        try socket.writeRecord(call.encode(arguments: argumentPrefix + arguments))
        return nextXID
    }

    public func close() { socket.shutdownBoth() }
}

/// TT_RPC_* numbers (mp_rpc_interface.h).
public enum TtProcedure: UInt32, Sendable {
    case null = 0, dispatch, updateMessage, joinFile, quitFile, joinSession, quitSession, nextMessage
    case addPattern, deletePattern, declarePtype, setFdChannel, setProperty, addProperty, getProperty
    case propertyCount, propertyName, propertyNamesCount, allocProcidKey, closeProcid
    case otypeDerivedsCount, otypeDerived, otypeBase, otypeIsDerived, otypeOsigCount, otypeHsigCount
    case otypeOsigOp, otypeHsigOp, otypeOsigArgsCount, otypeHsigArgsCount, otypeOsigArgMode
    case otypeHsigArgMode, otypeOsigArgType, otypeHsigArgType, hDispatch, hUpdateMessage
    case dispatch2, updateMessage2, messageRead2, dispatchOnExit, undeclarePtype, existsPtype
    case unblockPtype, joinContext, quitContext, dispatchWithContext, dispatch2WithContext
    case addPatternWithContext, loadTypes
    case verifySession = 400
}

public extension RPCConnection {
    /// Connects to the session at `address` with its advertised auth level.
    static func session(at address: String) throws -> RPCConnection {
        guard let parsed = TtSessionAddress(parsing: address) else { throw TtStatus.errSession }
        let connection: RPCConnection
        do {
            connection = try connect(host: parsed.host, program: parsed.program, version: UInt32(parsed.rpcVersion))
        } catch { throw TtStatus.errNoMP }
        switch parsed.authLevel {
        case .iceAuth:
            guard let cookie = TtAuthority.cookie(networkID: parsed.authNetworkID) else {
                throw TtStatus.authFileEntryMissing
            }
            connection.useCookie(cookie)
        case .unix, .none: connection.useUnixCredential()
        case .des: throw TtStatus.errAuthorization
        }
        return connection
    }

    func call(_ procedure: TtProcedure, _ body: (inout XDRWriter) -> Void = { _ in }) throws -> XDRReader {
        var w = XDRWriter(version: Int32(version))
        body(&w)
        return XDRReader(try call(procedure.rawValue, w.bytes), version: Int32(version))
    }

    /// For the many calls whose whole reply is a Tt_status.
    func status(_ procedure: TtProcedure, _ body: (inout XDRWriter) -> Void) throws -> TtStatus {
        var r = try call(procedure, body)
        return TtStatus(try r.int())
    }

    func send(oneWay procedure: TtProcedure, _ body: (inout XDRWriter) -> Void) throws {
        var w = XDRWriter(version: Int32(version))
        body(&w)
        try send(oneWay: procedure.rawValue, w.bytes)
    }
}
