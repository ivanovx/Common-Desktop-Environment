// Leaf objects of the ToolTalk wire protocol: arguments, contexts, procids
// and session references (lib/mp/mp_arg.C, mp_context.C, mp_msg_context.C,
// mp_pat_context.C, mp_procid.C, mp_session.C).

/// `_Tt_arg`.
public struct TtArg: Hashable, Sendable {
    /// `_Tt_arg::stored_data_type`.
    public enum Value: Hashable, Sendable {
        case unset
        case int(Int32)
        case bytes([UInt8]?)

        var dataType: Int32 {
            switch self {
            case .unset: return 0
            case .int: return 1
            case .bytes: return 2
            }
        }
    }

    public var mode: TtMode
    public var type: String?
    public var name: String?
    public var value: Value

    public init(mode: TtMode, type: String?, name: String? = nil, value: Value = .unset) {
        self.mode = mode
        self.type = type
        self.name = name
        self.value = value
    }

    public static func string(_ mode: TtMode, _ type: String = "string", _ value: String?) -> TtArg {
        TtArg(mode: mode, type: type, value: .bytes(value.map { Array($0.utf8) }))
    }

    public var stringValue: String? {
        guard case .bytes(let data?) = value else { return nil }
        let end = data.firstIndex(of: 0) ?? data.endIndex
        return String(decoding: data[..<end], as: UTF8.self)
    }

    public var intValue: Int32? {
        if case .int(let value) = value { return value }
        return nil
    }

    public func encode(to w: inout XDRWriter) {
        w.enum(mode)
        w.ttString(type)
        if w.version < TtProtocol.pushRotateXDRVersion {
            w.ttString(nil) // the never used `_matched_type`
        }
        w.ttString(name)
        w.int(value.dataType)
        switch value {
        case .int(let v): w.int(v)
        case .bytes(let data): w.ttBytes(data)
        case .unset: w.ttBytes(nil)
        }
    }

    public static func decode(from r: inout XDRReader) throws -> TtArg {
        let mode: TtMode = try r.enum()
        let type = try r.ttString()
        if r.version < TtProtocol.pushRotateXDRVersion { _ = try r.ttBytes() }
        let name = try r.ttString()
        let dataType = try r.int()
        let value: Value
        if dataType == 1 {
            value = .int(try r.int())
        } else {
            let data = try r.ttBytes()
            value = dataType == 0 ? .unset : .bytes(data)
        }
        return TtArg(mode: mode, type: type, name: name, value: value)
    }

    /// `_Tt_arg::operator==`: compares only the value cells.
    public func sameValue(as other: TtArg) -> Bool {
        switch (value, other.value) {
        case (.unset, .unset): return true
        case (.int(let a), .int(let b)): return a == b
        case (.bytes(let a), .bytes(let b)): return (a ?? []) == (b ?? [])
        default: return false
        }
    }

    /// `_Tt_arg::match_score`: 0 = mismatch, otherwise a positive score.
    public func matchScore(_ messageArg: TtArg) -> Int {
        var score = 1
        if mode == messageArg.mode {
            score += 1
        } else if mode != .undefined {
            return 0
        }
        if type.orEmpty == messageArg.type.orEmpty {
            score += 1
        } else if type == "ALL" || messageArg.type == "ALL" {
            // wildcard type
        } else {
            return 0
        }
        switch value {
        case .unset:
            break
        case .int(let v):
            guard case .int(let m) = messageArg.value, m == v else { return 0 }
            score += 1
        case .bytes(let v):
            guard case .bytes(let m) = messageArg.value, (m ?? []) == (v ?? []) else { return 0 }
            score += 1
        }
        return score
    }
}

public func encodeArgs(_ args: [TtArg], to w: inout XDRWriter) { w.list(args) { $1.encode(to: &$0) } }
public func decodeArgs(from r: inout XDRReader) throws -> [TtArg] { try r.list { try TtArg.decode(from: &$0) } }

/// `_Tt_msg_context`: a slot name and its (optional) value.
public struct TtMessageContext: Hashable, Sendable {
    public var slotName: String?
    public var value: TtArg?

    public init(slotName: String?, value: TtArg?) {
        self.slotName = slotName
        self.value = value
    }

    public var isEnvironmentEntry: Bool { slotName?.first == "$" }
    public var environmentName: String { String((slotName ?? "").dropFirst()) }

    /// `_Tt_msg_context::stringRep`.
    public var stringRepresentation: String {
        switch value?.value {
        case .int(let v)?: return String(v)
        case .bytes?: return value?.stringValue ?? ""
        default: return ""
        }
    }

    public func encode(to w: inout XDRWriter) {
        w.ttString(slotName)
        w.pointer(value) { $1.encode(to: &$0) }
    }

    public static func decode(from r: inout XDRReader) throws -> TtMessageContext {
        TtMessageContext(slotName: try r.ttString(), value: try r.pointer { try TtArg.decode(from: &$0) })
    }
}

/// `_Tt_pat_context`: a slot name and the values it accepts (none = any).
public struct TtPatternContext: Hashable, Sendable {
    public var slotName: String?
    public var values: [TtArg]?

    public init(slotName: String?, values: [TtArg]? = []) {
        self.slotName = slotName
        self.values = values
    }

    public func encode(to w: inout XDRWriter) {
        w.ttString(slotName)
        w.pointer(values) { encodeArgs($1, to: &$0) }
    }

    public static func decode(from r: inout XDRReader) throws -> TtPatternContext {
        TtPatternContext(slotName: try r.ttString(), values: try r.pointer { try decodeArgs(from: &$0) })
    }
}

/// `_Tt_procid` as it travels on the wire.
public struct TtProcID: Hashable, Sendable {
    public var id: String?
    public var pid: Int32
    public var hostAddress: String?

    public init(id: String?, pid: Int32 = 0, hostAddress: String? = nil) {
        self.id = id
        self.pid = pid
        self.hostAddress = hostAddress
    }

    public var key: String { id ?? "" }

    public func encode(to w: inout XDRWriter) {
        w.ttString(id)
        w.int(pid) // xdr_long is four bytes on the wire
        w.ttBytes(hostAddress.map(Self.addressBytes))
    }

    public static func decode(from r: inout XDRReader) throws -> TtProcID {
        TtProcID(id: try r.ttString(), pid: try r.int(), hostAddress: try r.ttBytes().map(addressText))
    }

    /// libtt sends the IPv4 address as its four bytes (`_Tt_host_equiv::addr`),
    /// not as dotted text; the server connects back to it.
    private static func addressBytes(_ text: String) -> [UInt8] {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
        guard parts.count == 4, !parts.contains(nil) else { return Array(text.utf8) }
        return parts.compactMap { $0 }
    }

    private static func addressText(_ bytes: [UInt8]) -> String {
        bytes.count == 4 ? bytes.map(String.init).joined(separator: ".") : String(decoding: bytes, as: UTF8.self)
    }
}

/// `_Tt_session` as it travels on the wire: an id and an address string.
public struct TtSessionRef: Hashable, Sendable {
    public var id: String?
    public var address: String?

    public init(id: String?, address: String?) {
        self.id = id
        self.address = address
    }

    public func encode(to w: inout XDRWriter) {
        w.ttString(id)
        w.ttString(address)
    }

    public static func decode(from r: inout XDRReader) throws -> TtSessionRef {
        TtSessionRef(id: try r.ttString(), address: try r.ttString())
    }

    /// The process-tree form of the id: `"P " + address`.
    public var processTreeID: String { "P " + (address ?? "") }

    /// `_Tt_session::has_id`.
    public func has(id candidate: String?) -> Bool {
        guard let candidate, !candidate.isEmpty else { return false }
        if candidate == id { return true }
        if candidate == address { return true }
        if candidate.first == "P" {
            return String(candidate.dropFirst(2)) == (address ?? "")
        }
        return false
    }
}

/// `_Tt_qmsg_info`: static observers for which the sender must queue a
/// file-scoped message in the file's database. Always in XDR version 1.
public struct TtQueuedMessageInfo: Sendable {
    public var version: Int32 = 1
    public var id: Int32 = 0
    public var parts: Int32 = 0
    public var size: Int32 = 0
    public var messageID: Int32 = 0
    public var sender: String?
    public var categories: [Int32] = []
    public var ptypes: [String?] = []

    public init() {}

    public func encode(to w: inout XDRWriter) {
        var inner = XDRWriter(version: 1)
        for value in [version, id, parts, size] { inner.int(value) }
        inner.pointer(categories) { $0.list($1) { $0.int($1) } }
        inner.pointer(ptypes) { $0.stringList($1) }
        inner.int(messageID)
        inner.ttString(sender)
        w.raw(inner.bytes)
    }

    public static func decode(from r: inout XDRReader) throws -> TtQueuedMessageInfo {
        let outer = r.version
        r.version = 1
        defer { r.version = outer }
        var info = TtQueuedMessageInfo()
        info.version = try r.int()
        info.id = try r.int()
        info.parts = try r.int()
        info.size = try r.int()
        info.categories = try r.pointer { try $0.list { try $0.int() } } ?? []
        info.ptypes = try r.pointer { try $0.stringList() } ?? []
        info.messageID = try r.int()
        info.sender = try r.ttString()
        return info
    }
}

/// `_Tt_rpc_result`.
public struct TtRPCResult: Sendable {
    public var status: TtStatus = .ok
    /// Property values are binary; everything else here is text.
    public var bytes: [UInt8]? = []
    public var integer: Int32 = 0
    public init(status: TtStatus = .ok, bytes: [UInt8]?, integer: Int32 = 0) {
        self.status = status; self.bytes = bytes; self.integer = integer
    }
    public init(status: TtStatus = .ok, string: String? = "", integer: Int32 = 0) {
        self.init(status: status, bytes: string.map { Array($0.utf8) }, integer: integer)
    }
    public var string: String? { bytes.map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } }
    public func encode(to w: inout XDRWriter) { w.enum(status); w.ttBytes(bytes); w.int(integer) }
    public static func decode(from r: inout XDRReader) throws -> TtRPCResult {
        TtRPCResult(status: try r.enum(), bytes: try r.ttBytes(), integer: try r.int())
    }
}

/// `_tt_base64_encode`: most significant digit first, no leading zeroes.
public func ttBase64(_ value: UInt64) -> String {
    let digits = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_-")
    var rest = value, out: [Character] = []
    repeat { out.append(digits[Int(rest & 63)]); rest >>= 6 } while rest != 0
    return String(out.reversed())
}

/// `host:/path` (the network form used on the wire) to a local path.
public func ttLocalPath(fromNetwork path: String) -> String {
    guard let colon = path.firstIndex(of: ":"), !path[..<colon].contains("/") else { return path }
    return String(path[path.index(after: colon)...])
}
