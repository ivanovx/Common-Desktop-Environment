import Foundation

/// ONC RPC v2 procedures used by the legacy CDE message passer.
/// Values are fixed by cde/lib/tt/lib/mp/mp_rpc_interface.h and must never move.
public enum ToolTalkRPCProcedure: UInt32, CaseIterable, Sendable {
    case null = 0
    case dispatch = 1
    case updateMessage = 2
    case joinFile = 3
    case quitFile = 4
    case joinSession = 5
    case quitSession = 6
    case nextMessage = 7
    case addPattern = 8
    case deletePattern = 9
    case declarePType = 10
    case setFDChannel = 11
    case setProperty = 12
    case addProperty = 13
    case getProperty = 14
    case propertyCount = 15
    case propertyName = 16
    case propertyNamesCount = 17
    case allocateProcIDKey = 18
    case closeProcID = 19
    case otypeDerivedCount = 20
    case otypeDerived = 21
    case otypeBase = 22
    case otypeIsDerived = 23
    case otypeObserveCount = 24
    case otypeHandleCount = 25
    case otypeObserveOperation = 26
    case otypeHandleOperation = 27
    case otypeObserveArgumentCount = 28
    case otypeHandleArgumentCount = 29
    case otypeObserveArgumentMode = 30
    case otypeHandleArgumentMode = 31
    case otypeObserveArgumentType = 32
    case otypeHandleArgumentType = 33
    case handlerDispatch = 34
    case handlerUpdateMessage = 35
    case dispatchV2 = 36
    case updateMessageV2 = 37
    case messageReadV2 = 38
    case dispatchOnExit = 39
    case undeclarePType = 40
    case existsPType = 41
    case unblockPType = 42
    case joinContext = 43
    case quitContext = 44
    case dispatchWithContext = 45
    case dispatchV2WithContext = 46
    case addPatternWithContext = 47
    case loadTypes = 48
    case verifySession = 400
}

public enum ToolTalkXDRFailure: Error, LocalizedError {
    case truncated
    case invalidLength(UInt32)
    case unsupportedRPCMessage(UInt32)
    case invalidRecord
    case invalidValue(String)

    public var errorDescription: String? {
        switch self {
        case .truncated: return "truncated ToolTalk XDR/RPC record"
        case .invalidLength(let size): return "invalid XDR opaque length: \(size)"
        case .unsupportedRPCMessage(let kind): return "unsupported ONC RPC message type: \(kind)"
        case .invalidRecord: return "invalid ONC RPC record fragment"
        case .invalidValue(let reason): return reason
        }
    }
}

public enum ToolTalkRPCAcceptStatus: UInt32, Sendable {
    case success = 0
    case programUnavailable = 1
    case programVersionMismatch = 2
    case procedureUnavailable = 3
    case garbageArguments = 4
    case systemError = 5
}

public enum ToolTalkRPCServerAuthentication: Sendable {
    case none
    case unix(uid: UInt32)
    case iceAuth(cookie: Data)
}

/// XDR big-endian scalar and variable-length encodings used by ONC RPC.
public struct ToolTalkXDRWriter {
    public private(set) var data = Data()

    public init() {}

    public mutating func writeUInt32(_ value: UInt32) {
        var value = value.bigEndian
        withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
    }

    public mutating func writeInt32(_ value: Int32) { writeUInt32(UInt32(bitPattern: value)) }

    public mutating func writeUInt64(_ value: UInt64) {
        writeUInt32(UInt32(truncatingIfNeeded: value >> 32))
        writeUInt32(UInt32(truncatingIfNeeded: value))
    }

    public mutating func writeBool(_ value: Bool) { writeUInt32(value ? 1 : 0) }

    public mutating func writeFixedOpaque(_ value: Data) {
        data.append(value)
        let padding = (4 - (value.count & 3)) & 3
        if padding > 0 { data.append(contentsOf: repeatElement(0, count: padding)) }
    }

    /// Appends an already encoded XDR object without adding a length prefix or
    /// padding. Used for nested ToolTalk structures that have their own codec.
    public mutating func writeRawXDR(_ value: Data) {
        data.append(value)
    }

    public mutating func writeOpaque(_ value: Data) {
        writeUInt32(UInt32(clamping: value.count))
        writeFixedOpaque(value)
    }

    public mutating func writeString(_ value: String) { writeOpaque(Data(value.utf8)) }

    /// Encodes CDE `_Tt_string` (XDR version 2+): signed byte count, then
    /// padded opaque bytes; -1 is the distinct null-string value.
    public mutating func writeToolTalkString(_ value: String?) {
        writeToolTalkBytes(value.map { Data($0.utf8) })
    }

    public mutating func writeToolTalkBytes(_ value: Data?) {
        guard let value else { writeInt32(-1); return }
        writeInt32(Int32(clamping: value.count))
        writeFixedOpaque(value)
    }

    /// Encodes the legacy `tt_xdr_bstring` representation: an integer byte
    /// length followed by an XDR string (which carries its own length).
    public mutating func writeBString(_ value: String?) {
        guard let value else { writeInt32(0); return }
        writeBString(Data(value.utf8))
    }

    public mutating func writeBString(_ bytes: Data) {
        writeInt32(Int32(clamping: bytes.count))
        writeOpaque(bytes)
    }

    public mutating func writeAuthNone() {
        writeUInt32(0) // AUTH_NONE
        writeOpaque(Data())
    }

    public mutating func writeCallHeader(_ call: ToolTalkRPCCall) {
        writeUInt32(call.transactionID)
        writeUInt32(0) // CALL
        writeUInt32(2) // ONC RPC version
        writeUInt32(call.program)
        writeUInt32(call.version)
        writeUInt32(call.procedure)
        writeUInt32(call.credentialFlavor)
        writeOpaque(call.credential)
        writeUInt32(call.verifierFlavor)
        writeOpaque(call.verifier)
    }
}

public struct ToolTalkXDRReader {
    private let bytes: [UInt8]
    public private(set) var offset = 0
    public var remainingData: Data { Data(bytes[offset...]) }

    public init(data: Data) { bytes = Array(data) }

    public mutating func readUInt32() throws -> UInt32 {
        guard offset <= bytes.count, bytes.count - offset >= 4 else { throw ToolTalkXDRFailure.truncated }
        let value = (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
        offset += 4
        return value
    }

    public mutating func readInt32() throws -> Int32 { Int32(bitPattern: try readUInt32()) }

    public mutating func readUInt64() throws -> UInt64 {
        let high = UInt64(try readUInt32())
        let low = UInt64(try readUInt32())
        return (high << 32) | low
    }

    public mutating func readBool() throws -> Bool {
        let value = try readUInt32()
        guard value <= 1 else { throw ToolTalkXDRFailure.invalidValue("invalid XDR boolean") }
        return value == 1
    }

    public mutating func readFixedOpaque(count: Int) throws -> Data {
        guard count >= 0, offset <= bytes.count, count <= bytes.count - offset else {
            throw ToolTalkXDRFailure.truncated
        }
        let value = Data(bytes[offset..<(offset + count)])
        offset += count
        let padding = (4 - (count & 3)) & 3
        guard offset <= bytes.count, padding <= bytes.count - offset else { throw ToolTalkXDRFailure.truncated }
        // RFC 4506 requires zero bytes in XDR padding. Reject noncanonical
        // padding so malformed records cannot be accepted differently by peers.
        if padding > 0, bytes[offset..<(offset + padding)].contains(where: { $0 != 0 }) {
            throw ToolTalkXDRFailure.invalidValue("non-zero XDR padding")
        }
        offset += padding
        return value
    }

    public mutating func readOpaque(maximumLength: UInt32 = 16 * 1024 * 1024) throws -> Data {
        let count = try readUInt32()
        guard count <= maximumLength else { throw ToolTalkXDRFailure.invalidLength(count) }
        return try readFixedOpaque(count: Int(count))
    }

    public mutating func readString(maximumLength: UInt32 = 1024 * 1024) throws -> String {
        let value = try readOpaque(maximumLength: maximumLength)
        guard let string = String(data: value, encoding: .utf8) else {
            throw ToolTalkError.protocolError("XDR string is not UTF-8")
        }
        return string
    }

    public mutating func readToolTalkString(maximumLength: UInt32 = 1024 * 1024) throws -> String? {
        guard let bytes = try readToolTalkBytes(maximumLength: maximumLength) else { return nil }
        guard let value = String(data: bytes, encoding: .utf8) else {
            throw ToolTalkXDRFailure.invalidValue("ToolTalk string is not UTF-8")
        }
        return value
    }

    public mutating func readToolTalkBytes(maximumLength: UInt32 = 1024 * 1024) throws -> Data? {
        let count = try readInt32()
        if count == -1 { return nil }
        guard count >= 0, UInt32(count) <= maximumLength else {
            throw ToolTalkXDRFailure.invalidLength(UInt32(bitPattern: count))
        }
        return try readFixedOpaque(count: Int(count))
    }

    /// Decodes the legacy `tt_xdr_bstring` representation and verifies both
    /// encoded lengths agree before allocating the string.
    public mutating func readBString(maximumLength: UInt32 = 1024 * 1024) throws -> String? {
        guard let bytes = try readBStringBytes(maximumLength: maximumLength) else { return nil }
        guard let value = String(data: bytes, encoding: .utf8) else {
            throw ToolTalkError.protocolError("ToolTalk bstring is not UTF-8")
        }
        return value
    }

    public mutating func readBStringBytes(maximumLength: UInt32 = 1024 * 1024) throws -> Data? {
        let declaredLength = try readInt32()
        guard declaredLength >= 0, UInt32(declaredLength) <= maximumLength else {
            throw ToolTalkXDRFailure.invalidLength(UInt32(bitPattern: declaredLength))
        }
        guard declaredLength != 0 else { return nil }
        let bytes = try readOpaque(maximumLength: maximumLength)
        guard bytes.count == Int(declaredLength) else {
            throw ToolTalkError.protocolError("invalid ToolTalk bstring encoding")
        }
        return bytes
    }

    public mutating func readCallHeader() throws -> ToolTalkRPCCall {
        let xid = try readUInt32()
        let messageType = try readUInt32()
        guard messageType == 0 else { throw ToolTalkXDRFailure.unsupportedRPCMessage(messageType) }
        let rpcVersion = try readUInt32()
        guard rpcVersion == 2 else { throw ToolTalkError.protocolError("unsupported ONC RPC version \(rpcVersion)") }
        let program = try readUInt32()
        let version = try readUInt32()
        let procedureNumber = try readUInt32()
        let credentialFlavor = try readUInt32()
        let credential = try readOpaque(maximumLength: 400)
        let verifierFlavor = try readUInt32()
        let verifier = try readOpaque(maximumLength: 400)
        return ToolTalkRPCCall(transactionID: xid, rpcVersion: rpcVersion,
                               program: program, version: version, procedure: procedureNumber,
                               credentialFlavor: credentialFlavor, credential: credential,
                               verifierFlavor: verifierFlavor, verifier: verifier)
    }
}

public struct ToolTalkRPCCall: Sendable {
    public let transactionID: UInt32
    public let rpcVersion: UInt32
    public let program: UInt32
    public let version: UInt32
    public let procedure: UInt32
    public let credentialFlavor: UInt32
    public let credential: Data
    public let verifierFlavor: UInt32
    public let verifier: Data

    public init(transactionID: UInt32, rpcVersion: UInt32 = 2, program: UInt32,
                version: UInt32 = 4, procedure: UInt32,
                credentialFlavor: UInt32 = 0, credential: Data = Data(),
                verifierFlavor: UInt32 = 0, verifier: Data = Data()) {
        self.transactionID = transactionID
        self.rpcVersion = rpcVersion
        self.program = program
        self.version = version
        self.procedure = procedure
        self.credentialFlavor = credentialFlavor
        self.credential = credential
        self.verifierFlavor = verifierFlavor
        self.verifier = verifier
    }
}

/// ONC RPC credentials for legacy ToolTalk sessions. `unix` is the standard
/// AUTH_SYS credential; ICEAUTH is ToolTalk's per-call XDR cookie wrapper and
/// therefore keeps the ONC credential at AUTH_NONE.
public enum ToolTalkRPCAuthentication: Sendable {
    case none
    case unix(stamp: UInt32, machineName: String, uid: UInt32, gid: UInt32, groups: [UInt32])
    case iceAuth(cookie: Data)

    public func callFields() -> (flavor: UInt32, credential: Data, cookie: Data?) {
        switch self {
        case .none:
            return (0, Data(), nil)
        case .iceAuth(let cookie):
            return (0, Data(), cookie)
        case .unix(let stamp, let machineName, let uid, let gid, let groups):
            var writer = ToolTalkXDRWriter()
            writer.writeUInt32(stamp)
            writer.writeString(machineName)
            writer.writeUInt32(uid)
            writer.writeUInt32(gid)
            writer.writeUInt32(UInt32(clamping: groups.count))
            for group in groups { writer.writeUInt32(group) }
            return (1, writer.data, nil) // AUTH_SYS / AUTH_UNIX
        }
    }
}

public enum ToolTalkRPCRecord {
    /// ONC RPC record marking: one final fragment, up to 2^31-1 bytes.
    public static func frame(_ payload: Data) throws -> Data {
        guard payload.count <= 0x7fff_ffff else { throw ToolTalkXDRFailure.invalidRecord }
        var marker = (UInt32(payload.count) | 0x8000_0000).bigEndian
        var result = Data(bytes: &marker, count: MemoryLayout<UInt32>.size)
        result.append(payload)
        return result
    }

    /// Decodes a complete single-fragment record. Fragment accumulation from
    /// streams is performed by the socket transport before this method runs.
    public static func unframe(_ data: Data) throws -> Data {
        guard data.count >= 4 else { throw ToolTalkXDRFailure.truncated }
        let marker = data.prefix(4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).bigEndian }
        let isFinal = marker & 0x8000_0000 != 0
        let size = Int(marker & 0x7fff_ffff)
        guard isFinal, size == data.count - 4 else { throw ToolTalkXDRFailure.invalidRecord }
        return Data(data.dropFirst(4))
    }

    public static func successReply(transactionID: UInt32, payload: Data = Data()) -> Data {
        var writer = ToolTalkXDRWriter()
        writer.writeUInt32(transactionID)
        writer.writeUInt32(1) // REPLY
        writer.writeUInt32(0) // MSG_ACCEPTED
        writer.writeAuthNone()
        writer.writeUInt32(0) // SUCCESS
        var message = writer.data
        message.append(payload)
        return (try? frame(message)) ?? Data()
    }

    public static func acceptedErrorReply(transactionID: UInt32, status: UInt32,
                                          lowVersion: UInt32 = 0, highVersion: UInt32 = 0) -> Data {
        var writer = ToolTalkXDRWriter()
        writer.writeUInt32(transactionID)
        writer.writeUInt32(1) // REPLY
        writer.writeUInt32(0) // MSG_ACCEPTED
        writer.writeAuthNone()
        writer.writeUInt32(status)
        if status == 2 {
            writer.writeUInt32(lowVersion)
            writer.writeUInt32(highVersion)
        }
        return (try? frame(writer.data)) ?? Data()
    }

    public static func acceptedErrorReply(transactionID: UInt32, status: ToolTalkRPCAcceptStatus,
                                          lowVersion: UInt32 = 0, highVersion: UInt32 = 0) -> Data {
        acceptedErrorReply(transactionID: transactionID, status: status.rawValue,
                           lowVersion: lowVersion, highVersion: highVersion)
    }

    public static func deniedAuthReply(transactionID: UInt32, authStatus: UInt32) -> Data {
        var writer = ToolTalkXDRWriter()
        writer.writeUInt32(transactionID)
        writer.writeUInt32(1) // REPLY
        writer.writeUInt32(1) // MSG_DENIED
        writer.writeUInt32(1) // AUTH_ERROR
        writer.writeUInt32(authStatus)
        return (try? frame(writer.data)) ?? Data()
    }

    public static func decodeSuccessReply(_ data: Data, expectedTransactionID: UInt32) throws -> Data {
        var reader = ToolTalkXDRReader(data: data)
        let xid = try reader.readUInt32()
        guard xid == expectedTransactionID else {
            throw ToolTalkError.protocolError("ONC RPC transaction ID mismatch")
        }
        let messageType = try reader.readUInt32()
        guard messageType == 1 else { throw ToolTalkXDRFailure.unsupportedRPCMessage(messageType) }
        let replyStatus = try reader.readUInt32()
        guard replyStatus == 0 else { throw ToolTalkError.protocolError("ONC RPC denied the call") }
        _ = try reader.readUInt32() // verifier flavor
        _ = try reader.readOpaque(maximumLength: 400)
        let acceptStatus = try reader.readUInt32()
        guard acceptStatus == 0 else {
            throw ToolTalkError.protocolError("ONC RPC accept status \(acceptStatus)")
        }
        return reader.remainingData
    }
}

/// The legacy CDE local socket endpoint is derived from the session ID.
public enum ToolTalkLegacySocketAddress {
    public struct SessionAddress: Sendable {
        public let processID: Int
        public let program: UInt32
        public let authenticationLevel: UInt32
        public let serverUID: UInt32
        public let hostAddress: String
        public let rpcVersion: UInt32
        public let addressFormatVersion: UInt32
    }

    /// Reads the whitespace-separated address published by legacy ttsession:
    /// `01 pid program 1 auth uid host rpcVersion` (or its six-field 1.0 form).
    public static func parse(_ address: String) throws -> SessionAddress {
        let fields = address.split(whereSeparator: \.isWhitespace).map(String.init)
        guard fields.count == 8 || fields.count == 7,
              let format = UInt32(fields[0]), format == 1,
              let pid = Int(fields[1]),
              let program = UInt32(fields[2]),
              let auth = UInt32(fields[4]),
              let uid = UInt32(fields[5]),
              let rpcVersion = UInt32(fields[fields.count == 8 ? 7 : 3]) else {
            throw ToolTalkError.protocolError("invalid legacy ToolTalk session address")
        }
        if fields.count == 8, fields[3] != "1" {
            throw ToolTalkError.protocolError("unsupported legacy ToolTalk address layout")
        }
        let host = fields[6]
        guard !host.isEmpty else { throw ToolTalkError.protocolError("session address has no host") }
        return SessionAddress(processID: pid, program: program,
                              authenticationLevel: auth, serverUID: uid,
                              hostAddress: host, rpcVersion: rpcVersion,
                              addressFormatVersion: format)
    }

    public static func path(sessionID: String) -> String {
        "/tmp/.TT" + sessionID.replacingOccurrences(of: " ", with: "_")
    }
}
