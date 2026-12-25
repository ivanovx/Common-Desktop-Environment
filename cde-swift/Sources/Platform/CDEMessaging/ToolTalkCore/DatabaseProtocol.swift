// The object and file database protocol, RPC program 100083 version 1
// (lib/db/db_server.h, db_server_xdr.C). Only the second generation calls
// (101 and up) are modelled: 2...24 expose raw NetISAM files and are used
// by pre-1.1 clients alone.

public enum TtDatabaseProtocol {
    public static let program: UInt32 = 100083
    public static let version: UInt32 = 1

    public static let sessionProperty = "_TT_SESSIONS"
    public static let typeProperty = "_NODE_TYPE"
    public static let modificationProperty = "_MODIFICATION_DATE"
    public static let forwardPointerProperty = "_NEW_OIDKEY"
}

public enum TtDatabaseProcedure: UInt32, Sendable {
    case null = 0
    case oldMinimumAuthLevel = 1
    case minimumAuthLevel = 101, filePartition, createFile, createObject, removeFile, removeObject, moveFile
    case setFileProperties, setFileProperty, addFileProperty, deleteFileProperty, fileProperty, fileProperties
    case fileObjects, setFileAccess, fileAccess
    case setObjectProperties, setObjectProperty, addObjectProperty, deleteObjectProperty
    case objectProperty, objectProperties, setObjectType, objectType, setObjectFile, objectFile
    case setObjectAccess, objectAccess, isFileInDatabase, isObjectInDatabase
    case queueMessage, dequeueMessages, fileToNetfile, netfileToFile
    case allSessions, garbageCollect, deleteSession
}

/// `_Tt_db_results`.
public struct TtDatabaseResult: TtEnumeration, Error {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    private init(_ value: Int32) { rawValue = value }

    public static let ok = Self(0), forwardPointer = Self(1), sameObjectID = Self(2)
    public static let connectionFailed = Self(3), openFailed = Self(4), locked = Self(5)
    public static let rpcConnectionFailed = Self(6), rpcFailed = Self(7), corrupt = Self(8), diskFull = Self(9)
    public static let illegalFile = Self(10), illegalObject = Self(11), illegalProperty = Self(12)
    public static let illegalMessage = Self(13), sameFile = Self(14), sameObject = Self(15)
    public static let fileExists = Self(16), objectExists = Self(17), noSuchFile = Self(18)
    public static let noSuchObject = Self(19), noSuchProperty = Self(20), accessDenied = Self(21)
    public static let noAccessInfo = Self(22), noOtype = Self(23), otypeAlreadySet = Self(24)
    public static let updateConflict = Self(25), propertyCacheError = Self(26), unimplemented = Self(27)

    public var description: String { "TT_DB(\(rawValue))" }

    /// `_tt_get_api_error` for object specs.
    public var specStatus: TtStatus {
        switch self {
        case .ok: return .ok
        case .forwardPointer: return .wrnStaleObjid
        case .sameObjectID, .sameObject: return .wrnSameObjid
        case .rpcConnectionFailed, .rpcFailed, .connectionFailed: return .errDBAvail
        case .openFailed: return .errDBExist
        case .noSuchObject: return .errObjid
        case .noSuchProperty: return .errPropName
        case .noOtype: return .errOtype
        case .otypeAlreadySet: return .errReadOnly
        case .updateConflict: return .errDBUpdate
        case .corrupt, .noAccessInfo: return .errDBConsist
        case .diskFull: return .errDBFull
        case .accessDenied: return .errAccess
        case .illegalFile: return .errPath
        default: return .errInternal
        }
    }

    /// `_tt_get_api_error` for files.
    public var fileStatus: TtStatus {
        switch self {
        case .ok: return .ok
        case .rpcConnectionFailed, .connectionFailed, .locked: return .errDBAvail
        case .diskFull: return .errDBFull
        case .corrupt: return .errDBConsist
        case .openFailed: return .errDBExist
        case .illegalFile: return .errPath
        case .accessDenied: return .errAccess
        default: return .errInternal
        }
    }
}

public struct TtDatabaseProperty: Hashable, Sendable {
    public var name: String
    public var values: [[UInt8]]
    public init(_ name: String, _ values: [[UInt8]] = []) { self.name = name; self.values = values }
    public init(_ name: String, text: String) { self.init(name, [Array(text.utf8)]) }

    public func encode(to w: inout XDRWriter) {
        w.cString(name)
        w.uint(UInt32(values.count))
        for value in values { w.opaque(value) }
    }

    public static func decode(from r: inout XDRReader) throws -> TtDatabaseProperty {
        let name = try r.cString()
        return TtDatabaseProperty(name, try r.list { try $0.opaque() })
    }
}

/// Owner and mode; -1 (all bits) means "anyone".
public struct TtDatabaseAccess: Hashable, Sendable, Codable {
    public var user: UInt32
    public var group: UInt32
    public var mode: UInt32
    public init(user: UInt32, group: UInt32, mode: UInt32) { self.user = user; self.group = group; self.mode = mode }
    public static let open = TtDatabaseAccess(user: .max, group: .max, mode: .max)

    public func encode(to w: inout XDRWriter) { w.uint(user); w.uint(group); w.uint(mode) }
    public static func decode(from r: inout XDRReader) throws -> TtDatabaseAccess {
        TtDatabaseAccess(user: try r.uint(), group: try r.uint(), mode: try r.uint())
    }
}

/// `_Tt_db_key`: `version|host id|seconds|counter`, unique per object.
public enum TtObjectID {
    public static func key(of objid: String) -> String { String(objid.prefix { $0 != ":" }) }

    public static func host(of objid: String) -> String? {
        let parts = objid.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false)
        return parts.count >= 3 && !parts[2].isEmpty ? String(parts[2]) : nil
    }

    public static func make(key: String, host: String, partition: String) -> String {
        "\(key):NFS:\(host):\(partition)"
    }
}

public extension XDRWriter {
    /// `xdr_string`; unlike `ttString` it has no null form.
    mutating func cString(_ value: String?) { opaque(Array((value ?? "").utf8)) }
    mutating func properties(_ values: [TtDatabaseProperty]) { list(values) { $1.encode(to: &$0) } }
}

public extension XDRReader {
    mutating func cString() throws -> String { String(decoding: try opaque().prefix { $0 != 0 }, as: UTF8.self) }
    mutating func properties() throws -> [TtDatabaseProperty] { try list { try TtDatabaseProperty.decode(from: &$0) } }
}
