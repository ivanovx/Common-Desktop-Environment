// ToolTalk enumerations and status codes, with the exact numeric values of
// <Tt/tt_c.h>. They are modelled as Int32-backed structs rather than Swift
// enums so that any value received from a legacy peer survives decoding and
// re-encoding unchanged.

public protocol TtEnumeration: RawRepresentable, Hashable, Sendable, CustomStringConvertible
    where RawValue == Int32 {}

public extension TtEnumeration {
    /// Bit used for this value in the pattern masks (`1 << value`).
    var bit: Int32 { rawValue >= 0 && rawValue < 31 ? Int32(1) << rawValue : 0 }
}

/// Lets `catch TtStatus.errNoMP` name a single value.
public func ~= <E: TtEnumeration & Error>(pattern: E, error: any Error) -> Bool { (error as? E) == pattern }

public struct TtState: TtEnumeration {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    public static let created = TtState(rawValue: 0)
    public static let sent = TtState(rawValue: 1)
    public static let handled = TtState(rawValue: 2)
    public static let failed = TtState(rawValue: 3)
    public static let queued = TtState(rawValue: 4)
    public static let started = TtState(rawValue: 5)
    public static let rejected = TtState(rawValue: 6)
    public static let returned = TtState(rawValue: 7)
    public static let accepted = TtState(rawValue: 8)
    public static let abstained = TtState(rawValue: 9)
    public var isFinal: Bool { self == .handled || self == .failed || self == .returned }
    public var description: String {
        ["TT_CREATED", "TT_SENT", "TT_HANDLED", "TT_FAILED", "TT_QUEUED", "TT_STARTED",
         "TT_REJECTED", "TT_RETURNED", "TT_ACCEPTED", "TT_ABSTAINED"][safe: rawValue] ?? "Tt_state(\(rawValue))"
    }
}

public struct TtClass: TtEnumeration {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    public static let undefined = TtClass(rawValue: 0)
    public static let notice = TtClass(rawValue: 1)
    public static let request = TtClass(rawValue: 2)
    public static let offer = TtClass(rawValue: 3)
    public var description: String {
        ["TT_CLASS_UNDEFINED", "TT_NOTICE", "TT_REQUEST", "TT_OFFER"][safe: rawValue] ?? "Tt_class(\(rawValue))"
    }
}

public struct TtScope: TtEnumeration {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    public static let none = TtScope(rawValue: 0)
    public static let session = TtScope(rawValue: 1)
    public static let file = TtScope(rawValue: 2)
    public static let both = TtScope(rawValue: 3)
    public static let fileInSession = TtScope(rawValue: 4)
    public var description: String {
        ["TT_SCOPE_NONE", "TT_SESSION", "TT_FILE", "TT_BOTH", "TT_FILE_IN_SESSION"][safe: rawValue] ?? "Tt_scope(\(rawValue))"
    }
}

public struct TtCategory: TtEnumeration {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    public static let undefined = TtCategory(rawValue: 0)
    public static let observe = TtCategory(rawValue: 1)
    public static let handle = TtCategory(rawValue: 2)
    public static let handlePush = TtCategory(rawValue: 3)
    public static let handleRotate = TtCategory(rawValue: 4)
    public var isHandler: Bool { self == .handle || self == .handlePush || self == .handleRotate }
    public var description: String {
        ["TT_CATEGORY_UNDEFINED", "TT_OBSERVE", "TT_HANDLE", "TT_HANDLE_PUSH", "TT_HANDLE_ROTATE"][safe: rawValue]
            ?? "Tt_category(\(rawValue))"
    }
}

public struct TtAddress: TtEnumeration {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    public static let procedure = TtAddress(rawValue: 0)
    public static let object = TtAddress(rawValue: 1)
    public static let handler = TtAddress(rawValue: 2)
    public static let otype = TtAddress(rawValue: 3)
    public var description: String {
        ["TT_PROCEDURE", "TT_OBJECT", "TT_HANDLER", "TT_OTYPE"][safe: rawValue] ?? "Tt_address(\(rawValue))"
    }
}

/// Tt_disposition is a bit set: TT_QUEUE and TT_START may be combined.
public struct TtDisposition: TtEnumeration, OptionSet {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    public static let discard = TtDisposition([])
    public static let queue = TtDisposition(rawValue: 1)
    public static let start = TtDisposition(rawValue: 2)
    public var description: String {
        if isEmpty { return "TT_DISCARD" }
        var parts: [String] = []
        if contains(.queue) { parts.append("TT_QUEUE") }
        if contains(.start) { parts.append("TT_START") }
        return parts.joined(separator: "+")
    }
}

public struct TtMode: TtEnumeration {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    public static let undefined = TtMode(rawValue: 0)
    public static let `in` = TtMode(rawValue: 1)
    public static let out = TtMode(rawValue: 2)
    public static let `inout` = TtMode(rawValue: 3)
    public var isOutput: Bool { self == .out || self == .inout }
    public var description: String {
        ["TT_MODE_UNDEFINED", "TT_IN", "TT_OUT", "TT_INOUT"][safe: rawValue] ?? "Tt_mode(\(rawValue))"
    }
}

public struct TtStatus: TtEnumeration, Error {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    public init(_ rawValue: Int32) { self.rawValue = rawValue }

    public static let ok = TtStatus(0)
    public static let wrnNotFound = TtStatus(1)
    public static let wrnStaleObjid = TtStatus(2)
    public static let wrnStopped = TtStatus(3)
    public static let wrnSameObjid = TtStatus(4)
    public static let wrnStartMessage = TtStatus(5)
    public static let wrnNotEnabled = TtStatus(6)
    public static let wrnAppFirst = TtStatus(512)
    public static let wrnLast = TtStatus(1024)
    public static let errClass = TtStatus(1025)
    public static let errDBAvail = TtStatus(1026)
    public static let errDBExist = TtStatus(1027)
    public static let errFile = TtStatus(1028)
    public static let errInvalid = TtStatus(1029)
    public static let errMode = TtStatus(1031)
    public static let errAccess = TtStatus(1032)
    public static let errNoMP = TtStatus(1033)
    public static let errNotHandler = TtStatus(1034)
    public static let errNum = TtStatus(1035)
    public static let errObjid = TtStatus(1036)
    public static let errOp = TtStatus(1037)
    public static let errOtype = TtStatus(1038)
    public static let errAddress = TtStatus(1039)
    public static let errPath = TtStatus(1040)
    public static let errPointer = TtStatus(1041)
    public static let errProcid = TtStatus(1042)
    public static let errPropLen = TtStatus(1043)
    public static let errPropName = TtStatus(1044)
    public static let errPtype = TtStatus(1045)
    public static let errDisposition = TtStatus(1046)
    public static let errScope = TtStatus(1047)
    public static let errSession = TtStatus(1048)
    public static let errVtype = TtStatus(1049)
    public static let errNoValue = TtStatus(1050)
    public static let errInternal = TtStatus(1051)
    public static let errReadOnly = TtStatus(1052)
    public static let errNoMatch = TtStatus(1053)
    public static let errUnimp = TtStatus(1054)
    public static let errOverflow = TtStatus(1055)
    public static let errPtypeStart = TtStatus(1056)
    public static let errCategory = TtStatus(1057)
    public static let errDBUpdate = TtStatus(1058)
    public static let errDBFull = TtStatus(1059)
    public static let errDBConsist = TtStatus(1060)
    public static let errState = TtStatus(1061)
    public static let errNoMem = TtStatus(1062)
    public static let errSlotName = TtStatus(1063)
    public static let errXDR = TtStatus(1064)
    public static let errNetFile = TtStatus(1065)
    public static let errTooLate = TtStatus(1066)
    public static let errAuthorization = TtStatus(1067)
    public static let errVersionMismatch = TtStatus(1068)
    public static let authFileAccess = TtStatus(1400)
    public static let authFileLock = TtStatus(1401)
    public static let authFileLockTimeout = TtStatus(1402)
    public static let authFileUnlock = TtStatus(1403)
    public static let authFileMissing = TtStatus(1404)
    public static let authFileEntryMissing = TtStatus(1405)
    public static let authFileWrite = TtStatus(1406)
    public static let errAppFirst = TtStatus(1536)
    public static let errLast = TtStatus(2047)
    public static let statusLast = TtStatus(2048)

    public var isError: Bool { rawValue > TtStatus.wrnLast.rawValue }
    public var isWarning: Bool { rawValue > 0 && rawValue <= TtStatus.wrnLast.rawValue }

    private static let names: [Int32: String] = [
        0: "TT_OK", 1: "TT_WRN_NOTFOUND", 2: "TT_WRN_STALE_OBJID", 3: "TT_WRN_STOPPED",
        4: "TT_WRN_SAME_OBJID", 5: "TT_WRN_START_MESSAGE", 6: "TT_WRN_NOT_ENABLED",
        1025: "TT_ERR_CLASS", 1026: "TT_ERR_DBAVAIL", 1027: "TT_ERR_DBEXIST", 1028: "TT_ERR_FILE",
        1029: "TT_ERR_INVALID", 1031: "TT_ERR_MODE", 1032: "TT_ERR_ACCESS", 1033: "TT_ERR_NOMP",
        1034: "TT_ERR_NOTHANDLER", 1035: "TT_ERR_NUM", 1036: "TT_ERR_OBJID", 1037: "TT_ERR_OP",
        1038: "TT_ERR_OTYPE", 1039: "TT_ERR_ADDRESS", 1040: "TT_ERR_PATH", 1041: "TT_ERR_POINTER",
        1042: "TT_ERR_PROCID", 1043: "TT_ERR_PROPLEN", 1044: "TT_ERR_PROPNAME", 1045: "TT_ERR_PTYPE",
        1046: "TT_ERR_DISPOSITION", 1047: "TT_ERR_SCOPE", 1048: "TT_ERR_SESSION", 1049: "TT_ERR_VTYPE",
        1050: "TT_ERR_NO_VALUE", 1051: "TT_ERR_INTERNAL", 1052: "TT_ERR_READONLY",
        1053: "TT_ERR_NO_MATCH", 1054: "TT_ERR_UNIMP", 1055: "TT_ERR_OVERFLOW",
        1056: "TT_ERR_PTYPE_START", 1057: "TT_ERR_CATEGORY", 1058: "TT_ERR_DBUPDATE",
        1059: "TT_ERR_DBFULL", 1060: "TT_ERR_DBCONSIST", 1061: "TT_ERR_STATE", 1062: "TT_ERR_NOMEM",
        1063: "TT_ERR_SLOTNAME", 1064: "TT_ERR_XDR", 1065: "TT_ERR_NETFILE", 1066: "TT_ERR_TOOLATE",
        1067: "TT_ERR_AUTHORIZATION", 1068: "TT_ERR_VERSION_MISMATCH",
        1400: "TT_AUTHFILE_ACCESS", 1401: "TT_AUTHFILE_LOCK", 1402: "TT_AUTHFILE_LOCK_TIMEOUT",
        1403: "TT_AUTHFILE_UNLOCK", 1404: "TT_AUTHFILE_MISSING", 1405: "TT_AUTHFILE_ENTRY_MISSING",
        1406: "TT_AUTHFILE_WRITE",
    ]
    public var description: String { TtStatus.names[rawValue] ?? "Tt_status(\(rawValue))" }
}

/// Bits of `_Tt_message::_flags` (mp_message.h `_Tt_message_flagbits`).
public struct TtMessageFlags: OptionSet, Hashable, Sendable {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    public static let isRemote = TtMessageFlags(rawValue: 1 << 0)
    public static let observersOnly = TtMessageFlags(rawValue: 1 << 1)
    public static let isSuper = TtMessageFlags(rawValue: 1 << 2)
    public static let updateXDRMode = TtMessageFlags(rawValue: 1 << 3)
    public static let observersMatch = TtMessageFlags(rawValue: 1 << 4)
    public static let isStartMessage = TtMessageFlags(rawValue: 1 << 5)
    public static let observer = TtMessageFlags(rawValue: 1 << 6)
    public static let awaitingReply = TtMessageFlags(rawValue: 1 << 7)
}

/// `_TT_MSK_*` field guards used by `_Tt_message::xdr`.
public struct TtMessageFields: OptionSet, Hashable, Sendable {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    public static let id = TtMessageFields(rawValue: 1 << 0)
    public static let messageClass = TtMessageFields(rawValue: 1 << 1)
    public static let state = TtMessageFields(rawValue: 1 << 2)
    public static let paradigm = TtMessageFields(rawValue: 1 << 3)
    public static let scope = TtMessageFields(rawValue: 1 << 4)
    public static let reliability = TtMessageFields(rawValue: 1 << 5)
    public static let opnum = TtMessageFields(rawValue: 1 << 6)
    public static let uid = TtMessageFields(rawValue: 1 << 7)
    public static let gid = TtMessageFields(rawValue: 1 << 8)
    public static let status = TtMessageFields(rawValue: 1 << 9)
    public static let flags = TtMessageFields(rawValue: 1 << 10)
    public static let session = TtMessageFields(rawValue: 1 << 11)
    public static let sender = TtMessageFields(rawValue: 1 << 12)
    public static let handler = TtMessageFields(rawValue: 1 << 13)
    public static let file = TtMessageFields(rawValue: 1 << 14)
    public static let object = TtMessageFields(rawValue: 1 << 15)
    public static let op = TtMessageFields(rawValue: 1 << 16)
    public static let args = TtMessageFields(rawValue: 1 << 17)
    public static let otype = TtMessageFields(rawValue: 1 << 18)
    public static let senderPtype = TtMessageFields(rawValue: 1 << 19)
    public static let handlerPtype = TtMessageFields(rawValue: 1 << 20)
    public static let patternID = TtMessageFields(rawValue: 1 << 21)
    public static let rsessions = TtMessageFields(rawValue: 1 << 22)
    public static let statusString = TtMessageFields(rawValue: 1 << 23)
    public static let contexts = TtMessageFields(rawValue: 1 << 24)
    public static let offerees = TtMessageFields(rawValue: 1 << 25)

    /// `_Tt_message::base_constructor` default set.
    public static let defaults: TtMessageFields = [.id, .messageClass, .state, .paradigm, .scope,
                                                   .uid, .gid, .status, .flags]
}

/// Protocol versions (mp_rpc_interface.h).
public enum TtProtocol {
    public static let rpcVersion: Int32 = 4
    public static let offerRPCVersion: Int32 = 4
    public static let xdrVersion: Int32 = 3
    public static let typesDBDefaultXDRVersion: Int32 = 1
    public static let contextsXDRVersion: Int32 = 3
    public static let pushRotateXDRVersion: Int32 = 4
    public static let xatomVersion = 1
    /// Seconds a procid may leave a delivered message unread (mp_procid.h).
    public static let messageTimeout = 300

    public static let xatomName = "_SUN_TT_SESSION"
    public static let cdeXatomName = "TT_SESSION"
    public static let startToken = "_SUN_TT_TOKEN"
    public static let cdeStartToken = "TT_TOKEN"
    public static let fileHint = "_SUN_TT_FILE"
    public static let cdeFileHint = "TT_FILE"
    public static let startSID = "_SUN_TT_SID"
    public static let cdeStartSID = "_TT_SID"
}

public extension Array {
    subscript(safe index: Int32) -> Element? {
        index >= 0 && Int(index) < count ? self[Int(index)] : nil
    }
}
