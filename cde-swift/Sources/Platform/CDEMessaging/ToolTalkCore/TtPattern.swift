// `_Tt_pattern` (lib/mp/mp_pattern.C) and the static type database: signatures,
// ptypes, otypes (slib/mp_signature.C, mp_ptype.C, mp_otype.C, mp_typedb.C).

import Foundation

/// A pattern as registered by a client. Every list is an object pointer on
/// the wire, so `nil` and `[]` are distinct there but equivalent for matching.
public struct TtPattern: Sendable {
    public var id: String?
    public var category: TtCategory = .undefined
    public var classes: Int32 = 0
    public var states: Int32 = 0
    public var paradigms: Int32 = 0
    public var scopes: Int32 = 0
    public var reliabilities: Int32 = 0
    public var files: [String?]? = []
    public var sessions: [String?]? = []
    public var ops: [String?]? = []
    public var opnums: [Int32]? = []
    public var objects: [String?]? = []
    public var otypes: [String?]? = []
    public var senders: [String?]? = []
    public var handlers: [String?]? = []
    public var senderPtypes: [String?]? = []
    public var handlerPtypes: [String?]? = []
    public var args: [TtArg]? = []
    public var contexts: [TtPatternContext]? = []

    public init(id: String? = nil) { self.id = id }

    public func encode(to w: inout XDRWriter) {
        w.ttString(id)
        w.enum(category)
        for mask in [classes, states, paradigms, scopes, reliabilities] { w.int(mask) }
        for list in [files, sessions, ops] { w.pointer(list) { $0.stringList($1) } }
        w.pointer(opnums) { $0.list($1) { $0.int($1) } }
        for list in [objects, otypes, senders, handlers, senderPtypes, handlerPtypes] {
            w.pointer(list) { $0.stringList($1) }
        }
        w.pointer(args) { encodeArgs($1, to: &$0) }
        if w.version >= TtProtocol.contextsXDRVersion {
            w.pointer(contexts) { $0.list($1) { $1.encode(to: &$0) } }
        }
    }

    public static func decode(from r: inout XDRReader) throws -> TtPattern {
        var p = TtPattern(id: try r.ttString())
        p.category = try r.enum()
        p.classes = try r.int()
        p.states = try r.int()
        p.paradigms = try r.int()
        p.scopes = try r.int()
        p.reliabilities = try r.int()
        p.files = try r.pointer { try $0.stringList() }
        p.sessions = try r.pointer { try $0.stringList() }
        p.ops = try r.pointer { try $0.stringList() }
        p.opnums = try r.pointer { try $0.list { try $0.int() } }
        p.objects = try r.pointer { try $0.stringList() }
        p.otypes = try r.pointer { try $0.stringList() }
        p.senders = try r.pointer { try $0.stringList() }
        p.handlers = try r.pointer { try $0.stringList() }
        p.senderPtypes = try r.pointer { try $0.stringList() }
        p.handlerPtypes = try r.pointer { try $0.stringList() }
        p.args = try r.pointer { try decodeArgs(from: &$0) }
        if r.version >= TtProtocol.contextsXDRVersion {
            p.contexts = try r.pointer { try $0.list { try TtPatternContext.decode(from: &$0) } }
        }
        return p
    }
}

/// `_Tt_signature`: one handle or observe declaration of a ptype or otype.
public struct TtSignature: Sendable {
    public var scope: TtScope = .session
    public var args: [TtArg]? = []
    public var messageClass: TtClass = .undefined
    public var category: TtCategory = .undefined
    public var op: String?
    public var reliability: TtDisposition = .discard
    public var opnum: Int32 = -1
    public var ptid: String?
    public var otid: String?
    public var superOtid: String?
    /// Context slot names (`_Tt_context` holds only the name).
    public var contexts: [String?]? = []
    /// Install order; used as a tie breaker like the C list order.
    public var timestamp: UInt32 = 0

    public init() {}

    public func encode(to w: inout XDRWriter) {
        w.enum(scope)
        w.pointer(args) { encodeArgs($1, to: &$0) }
        w.enum(messageClass)
        w.enum(category)
        w.ttString(op)
        w.enum(reliability)
        w.int(opnum)
        w.ttString(ptid)
        w.ttString(otid)
        w.ttString(superOtid)
        if w.version >= TtProtocol.contextsXDRVersion {
            w.pointer(contexts) { $0.stringList($1) }
        }
    }

    public static func decode(from r: inout XDRReader) throws -> TtSignature {
        var s = TtSignature()
        s.scope = try r.enum()
        s.args = try r.pointer { try decodeArgs(from: &$0) }
        s.messageClass = try r.enum()
        s.category = try r.enum()
        s.op = try r.ttString()
        s.reliability = try r.enum()
        s.opnum = try r.int()
        s.ptid = try r.ttString()
        s.otid = try r.ttString()
        s.superOtid = try r.ttString()
        if r.version >= TtProtocol.contextsXDRVersion {
            s.contexts = try r.pointer { try $0.stringList() }
        }
        return s
    }

    /// `_Tt_signature::match` (scope/class/otype then op/args/contexts).
    public func match(scope theScope: TtScope, messageClass theClass: TtClass, op theOp: String?,
                      args theArgs: [TtArg], otype theOtype: String?,
                      contexts theContexts: [TtMessageContext]) -> Int {
        if !otid.isEmptyTt {
            if theOtype.orEmpty != otid.orEmpty { return 0 }
        } else if scope != theScope {
            return 0
        }
        if messageClass != .undefined, messageClass != theClass { return 0 }
        if op.orEmpty != theOp.orEmpty { return 0 }
        let sigArgs = args ?? []
        if sigArgs.isEmpty { return 1 }
        if theArgs.count != sigArgs.count { return 0 }
        var score = 1
        for (sigArg, messageArg) in zip(sigArgs, theArgs) {
            let points = sigArg.matchScore(messageArg)
            if points <= 0 { return 0 }
            score += points
        }
        let slots = (contexts ?? []).map { $0.orEmpty }
        if slots.isEmpty { return score }
        // Both lists are sorted by slot name; every signature slot must be
        // present in the message.
        let messageSlots = theContexts.map { $0.slotName.orEmpty }
        var mi = 0, si = 0
        while mi < messageSlots.count, si < slots.count {
            if messageSlots[mi] < slots[si] {
                mi += 1
            } else if messageSlots[mi] == slots[si] {
                mi += 1; si += 1
            } else {
                return 0
            }
        }
        return si < slots.count ? 0 : score
    }
}

public struct TtPtypeProperty: Sendable {
    public var name: String?
    public var value: String?
    public init(name: String?, value: String?) { self.name = name; self.value = value }
}

/// `_Tt_ptype`.
public struct TtPtype: Sendable {
    public var ptid: String?
    public var properties: [TtPtypeProperty]? = []
    public var observeSignatures: [TtSignature]? = []
    public var handleSignatures: [TtSignature]? = []

    public init(ptid: String?) { self.ptid = ptid }

    public func property(_ name: String) -> String? {
        properties?.first { $0.name == name }?.value
    }

    public func encode(to w: inout XDRWriter) {
        w.ttString(ptid)
        w.pointer(properties) { $0.list($1) { $0.ttString($1.name); $0.ttString($1.value) } }
        w.pointer(observeSignatures) { $0.list($1) { $1.encode(to: &$0) } }
        w.pointer(handleSignatures) { $0.list($1) { $1.encode(to: &$0) } }
    }

    public static func decode(from r: inout XDRReader) throws -> TtPtype {
        var p = TtPtype(ptid: try r.ttString())
        p.properties = try r.pointer { try $0.list { TtPtypeProperty(name: try $0.ttString(), value: try $0.ttString()) } }
        p.observeSignatures = try r.pointer { try $0.list { try TtSignature.decode(from: &$0) } }
        p.handleSignatures = try r.pointer { try $0.list { try TtSignature.decode(from: &$0) } }
        return p
    }
}

/// `_Tt_otype`.
public struct TtOtype: Sendable {
    public var otid: String?
    public var ancestors: [String?]? = []
    public var inherited: [TtSignature]? = []
    public var observeSignatures: [TtSignature]? = []
    public var handleSignatures: [TtSignature]? = []
    public var visit: Int32 = 0

    public init(otid: String?) { self.otid = otid }

    public func encode(to w: inout XDRWriter) {
        w.ttString(otid)
        w.pointer(ancestors) { $0.stringList($1) }
        for list in [inherited, observeSignatures, handleSignatures] {
            w.pointer(list) { $0.list($1) { $1.encode(to: &$0) } }
        }
        w.int(visit)
    }

    public static func decode(from r: inout XDRReader) throws -> TtOtype {
        var o = TtOtype(otid: try r.ttString())
        o.ancestors = try r.pointer { try $0.stringList() }
        o.inherited = try r.pointer { try $0.list { try TtSignature.decode(from: &$0) } }
        o.observeSignatures = try r.pointer { try $0.list { try TtSignature.decode(from: &$0) } }
        o.handleSignatures = try r.pointer { try $0.list { try TtSignature.decode(from: &$0) } }
        o.visit = try r.int()
        return o
    }
}

/// `_Tt_typedb`: ptype and otype tables. Later entries replace earlier
/// ones with the same id, exactly like `_Tt_object_table::xdr` decoding.
public struct TtTypeDatabase: Sendable {
    public private(set) var ptypes: [String: TtPtype] = [:]
    public private(set) var otypes: [String: TtOtype] = [:]
    public private(set) var ptypeOrder: [String] = []
    public private(set) var otypeOrder: [String] = []

    public init() {}

    public mutating func insert(_ ptype: TtPtype) {
        let key = ptype.ptid.orEmpty
        if ptypes.updateValue(ptype, forKey: key) == nil { ptypeOrder.append(key) }
    }

    public mutating func insert(_ otype: TtOtype) {
        let key = otype.otid.orEmpty
        if otypes.updateValue(otype, forKey: key) == nil { otypeOrder.append(key) }
    }

    public mutating func merge(_ other: TtTypeDatabase) {
        for key in other.ptypeOrder { insert(other.ptypes[key]!) }
        for key in other.otypeOrder { insert(other.otypes[key]!) }
    }

    /// Decodes `version` + typedb, the content of a `types.xdr` file and
    /// of the TT_RPC_LOAD_TYPES argument.
    public static func decode(_ bytes: [UInt8]) throws -> TtTypeDatabase {
        var r = XDRReader(bytes, version: 1)
        let version = try r.int()
        guard version >= 1, version <= TtProtocol.pushRotateXDRVersion else {
            throw XDRError("unsupported types database version \(version)")
        }
        r.version = version
        var db = TtTypeDatabase()
        // The file holds a typedb *pointer*, then two table pointers.
        guard try r.int() == 0 else { return db }
        if try r.int() == 0 {
            for _ in 0..<(try r.count()) { db.insert(try TtPtype.decode(from: &r)) }
        }
        if try r.int() == 0 {
            for _ in 0..<(try r.count()) { db.insert(try TtOtype.decode(from: &r)) }
        }
        return db
    }

    public func encode(version: Int32 = TtProtocol.typesDBDefaultXDRVersion) -> [UInt8] {
        var w = XDRWriter(version: version)
        w.int(version)
        w.int(0)
        w.int(0)
        w.list(ptypeOrder) { $0.encode(ptypes[$1]!) }
        w.int(0)
        w.list(otypeOrder) { $0.encode(otypes[$1]!) }
        return w.bytes
    }

    /// The database search path of `_tt_map_xdr_dbpaths`: user, system,
    /// network. `TTPATH` (colon separated `user:system:network`) overrides.
    public static func searchPaths(environment: [String: String] = ProcessInfo.processInfo.environment,
                                   dataTop: String = "/usr/dt") -> [String] {
        if let configured = environment["TTPATH"], !configured.isEmpty {
            return configured.split(separator: ":", omittingEmptySubsequences: true).map { part in
                var isDirectory: ObjCBool = false
                let path = String(part)
                let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
                return exists && isDirectory.boolValue ? path + "/types.xdr" : path
            }
        }
        let openWindows = environment["OPENWINHOME"].flatMap { $0.isEmpty ? nil : $0 } ?? "/usr/openwin"
        return [(environment["HOME"] ?? "") + "/.tt/types.xdr", "/etc/tt/types.xdr",
                dataTop + "/appconfig/tttypes/types.xdr", openWindows + "/etc/tt/types.xdr"]
    }

    /// Loads and merges files. They are read right to left, so a database
    /// nearer the front of the path shadows the later ones. A missing or
    /// empty file is fine; a damaged one is reported and skipped.
    public static func load(paths: [String] = searchPaths(), report: (String) -> Void = { _ in }) -> TtTypeDatabase {
        var db = TtTypeDatabase()
        for path in paths.reversed() {
            guard let data = FileManager.default.contents(atPath: path), !data.isEmpty else { continue }
            do { db.merge(try decode([UInt8](data))) } catch { report("\(path): \(error)") }
        }
        return db
    }

    public mutating func removePtype(_ id: String) -> Bool {
        ptypeOrder.removeAll { $0 == id }
        return ptypes.removeValue(forKey: id) != nil
    }

    public mutating func removeOtype(_ id: String) -> Bool {
        otypeOrder.removeAll { $0 == id }
        return otypes.removeValue(forKey: id) != nil
    }

    /// Lowest XDR version able to represent every signature.
    public var requiredVersion: Int32 {
        var version = TtProtocol.typesDBDefaultXDRVersion
        var signatures: [TtSignature] = []
        for p in ptypes.values { signatures += (p.handleSignatures ?? []) + (p.observeSignatures ?? []) }
        for o in otypes.values { signatures += (o.handleSignatures ?? []) + (o.observeSignatures ?? []) }
        for s in signatures {
            if !(s.contexts ?? []).isEmpty { version = max(version, TtProtocol.contextsXDRVersion) }
            if s.category == .handlePush || s.category == .handleRotate {
                version = max(version, TtProtocol.pushRotateXDRVersion)
            }
        }
        return version
    }
}

private extension XDRWriter {
    mutating func encode(_ p: TtPtype) { p.encode(to: &self) }
    mutating func encode(_ o: TtOtype) { o.encode(to: &self) }
}
