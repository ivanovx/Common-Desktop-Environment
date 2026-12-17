// ONC RPC version 2 (RFC 5531) framing as used by ToolTalk over TCP and
// AF_UNIX stream sockets: record marking, call headers, replies.

public enum RPCAuthFlavor: UInt32, Sendable {
    case none = 0
    case unix = 1
    case short = 2
    case des = 3
}

public struct RPCCall: Sendable {
    public var xid: UInt32
    public var program: UInt32
    public var version: UInt32
    public var procedure: UInt32
    public var credentialFlavor: UInt32
    public var credential: [UInt8]
    /// The argument bytes that follow the header.
    public var arguments: ArraySlice<UInt8>

    public init(xid: UInt32, program: UInt32, version: UInt32, procedure: UInt32,
                credentialFlavor: UInt32 = 0, credential: [UInt8] = [], arguments: ArraySlice<UInt8> = []) {
        self.xid = xid
        self.program = program
        self.version = version
        self.procedure = procedure
        self.credentialFlavor = credentialFlavor
        self.credential = credential
        self.arguments = arguments
    }

    /// AUTH_UNIX / AUTH_SYS uid, if that flavour was used.
    public var unixUID: UInt32? {
        guard credentialFlavor == RPCAuthFlavor.unix.rawValue else { return nil }
        var r = XDRReader(credential)
        guard (try? r.uint()) != nil, (try? r.opaque()) != nil else { return nil }
        return try? r.uint()
    }

    public static func parse(_ record: [UInt8]) throws -> RPCCall {
        var r = XDRReader(record)
        let xid = try r.uint()
        guard try r.uint() == 0 else { throw XDRError("not an RPC call") }
        guard try r.uint() == 2 else { throw XDRError("unsupported RPC version") }
        let program = try r.uint(), version = try r.uint(), procedure = try r.uint()
        let flavor = try r.uint()
        let credential = try r.opaque()
        _ = try r.uint()
        _ = try r.opaque()
        return RPCCall(xid: xid, program: program, version: version, procedure: procedure,
                       credentialFlavor: flavor, credential: credential,
                       arguments: record[r.offset...])
    }

    public func encode(arguments args: [UInt8]) -> [UInt8] {
        var w = XDRWriter(capacity: 64 + args.count)
        w.uint(xid)
        w.uint(0)
        w.uint(2)
        w.uint(program)
        w.uint(version)
        w.uint(procedure)
        w.uint(credentialFlavor)
        w.opaque(credential)
        w.uint(0)
        w.uint(0)
        w.raw(args)
        return w.bytes
    }

    /// An AUTH_UNIX credential for the calling process.
    public static func unixCredential(machine: String, uid: UInt32, gid: UInt32, stamp: UInt32 = 0) -> [UInt8] {
        var w = XDRWriter()
        w.uint(stamp)
        w.opaque(Array(machine.utf8.prefix(255)))
        w.uint(uid)
        w.uint(gid)
        w.uint(0)
        return w.bytes
    }
}

public enum RPCAcceptStatus: UInt32, Sendable {
    case success = 0
    case programUnavailable = 1
    case programMismatch = 2
    case procedureUnavailable = 3
    case garbageArguments = 4
    case systemError = 5
}

public enum RPCAuthStatus: UInt32, Sendable {
    case ok = 0
    case badCredential = 1
    case rejectedCredential = 2
    case badVerifier = 3
    case rejectedVerifier = 4
    case tooWeak = 5
}

public enum RPCReply {
    public static func success(xid: UInt32, results: [UInt8]) -> [UInt8] {
        var w = XDRWriter(capacity: 24 + results.count)
        w.uint(xid); w.uint(1); w.uint(0)
        w.uint(0); w.uint(0)
        w.uint(RPCAcceptStatus.success.rawValue)
        w.raw(results)
        return w.bytes
    }

    public static func accepted(xid: UInt32, status: RPCAcceptStatus, low: UInt32 = 0, high: UInt32 = 0) -> [UInt8] {
        var w = XDRWriter()
        w.uint(xid); w.uint(1); w.uint(0)
        w.uint(0); w.uint(0)
        w.uint(status.rawValue)
        if status == .programMismatch { w.uint(low); w.uint(high) }
        return w.bytes
    }

    public static func authError(xid: UInt32, _ status: RPCAuthStatus) -> [UInt8] {
        var w = XDRWriter()
        w.uint(xid); w.uint(1); w.uint(1)
        w.uint(1)
        w.uint(status.rawValue)
        return w.bytes
    }

    /// Validates a reply and returns its result bytes.
    public static func results(_ record: [UInt8], xid: UInt32) throws -> ArraySlice<UInt8> {
        var r = XDRReader(record)
        guard try r.uint() == xid else { throw XDRError("RPC reply for another call") }
        guard try r.uint() == 1 else { throw XDRError("not an RPC reply") }
        if try r.uint() != 0 {
            let reject = try r.uint()
            throw reject == 1 ? TtStatus.errAuthorization : TtStatus.errVersionMismatch
        }
        _ = try r.uint()
        _ = try r.opaque()
        let status = try r.uint()
        switch status {
        case 0: break
        case RPCAcceptStatus.programMismatch.rawValue: throw TtStatus.errVersionMismatch
        case RPCAcceptStatus.procedureUnavailable.rawValue: throw TtStatus.errUnimp
        default: throw TtStatus.errInternal
        }
        return record[r.offset...]
    }
}

/// Record marking: a record is one or more fragments, each prefixed by a
/// big-endian word whose top bit marks the last fragment.
public enum RPCRecord {
    public static let maximumSize = 64 << 20

    public static func frame(_ payload: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(payload.count + 4)
        let header = UInt32(payload.count) | 0x8000_0000
        out.append(UInt8(header >> 24)); out.append(UInt8((header >> 16) & 0xff))
        out.append(UInt8((header >> 8) & 0xff)); out.append(UInt8(header & 0xff))
        out.append(contentsOf: payload)
        return out
    }

    /// Reads one complete record from a stream; nil at end of stream.
    public static func read(from socket: StreamSocket) throws -> [UInt8]? {
        var record: [UInt8] = []
        while true {
            guard let header = try socket.read(exactly: 4) else {
                if record.isEmpty { return nil }
                throw XDRError("connection closed inside an RPC record")
            }
            let word = UInt32(header[0]) << 24 | UInt32(header[1]) << 16 | UInt32(header[2]) << 8 | UInt32(header[3])
            let length = Int(word & 0x7fff_ffff)
            guard record.count + length <= maximumSize else { throw XDRError("RPC record too large") }
            if length > 0 {
                guard let fragment = try socket.read(exactly: length) else {
                    throw XDRError("connection closed inside an RPC fragment")
                }
                record.append(contentsOf: fragment)
            }
            if word & 0x8000_0000 != 0 { return record }
        }
    }
}
