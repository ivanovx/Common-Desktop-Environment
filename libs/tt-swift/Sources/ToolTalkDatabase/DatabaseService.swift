// rpc.ttdbserver: RPC program 100083 version 1 (bin/ttdbserverd/
// db_server_svc.C, db_server_functions.C). Every connection has its own
// thread; calls on different partitions run in parallel.

import Foundation
import ToolTalkCore
import ToolTalkSwift

public final class DatabaseService: @unchecked Sendable {
    /// Where the partitions' databases live; nil: <partition>/TT_DB.
    public let directory: String?
    public let accessChecking: Bool
    public var log: (String) -> Void = { _ in }

    private let lock = NSLock()
    private var partitions: [String: PartitionDatabase] = [:]
    private let collecting = NSLock()

    public init(directory: String? = nil, accessChecking: Bool = true) {
        self.directory = directory
        self.accessChecking = accessChecking
    }

    // MARK: - partitions

    func storePath(of partition: String) -> String {
        if let directory {
            let name = partition == "/" ? "root" : partition.dropFirst().replacingOccurrences(of: "/", with: "%2F")
            return directory + "/" + name + ".json"
        }
        return (partition == "/" ? "" : partition) + "/TT_DB/tt-swift.json"
    }

    /// `_tt_get_partition_db`: opens a partition's database on first use.
    func database(_ partition: String) throws -> PartitionDatabase {
        guard partition.hasPrefix("/") else { throw TtDatabaseResult.openFailed }
        lock.lock()
        defer { lock.unlock() }
        if let open = partitions[partition] { return open }
        do {
            let db = try PartitionDatabase(partition: partition, storePath: storePath(of: partition),
                                           checking: accessChecking)
            partitions[partition] = db
            return db
        } catch let result as TtDatabaseResult {
            log("cannot open the database of \(partition): \(result)")
            throw result
        }
    }

    /// Opens every partition that already has a database, so that the
    /// session functions see all of them.
    public func openExisting() {
        guard let mounts = try? String(contentsOfFile: "/proc/self/mounts", encoding: .utf8) else { return }
        var points: Set<String> = ["/"]
        for line in mounts.split(separator: "\n") {
            let fields = line.split(separator: " ")
            if fields.count >= 2 { points.insert(fields[1].replacingOccurrences(of: "\\040", with: " ")) }
        }
        for point in points where FileManager.default.fileExists(atPath: storePath(of: point)) {
            _ = try? database(point)
        }
    }

    private var openDatabases: [PartitionDatabase] { lock.withLock { Array(partitions.values) } }

    public func flush() { openDatabases.forEach { $0.flush() } }

    // MARK: - names

    /// The local part of `host:/path`.
    static func localPath(_ file: String) -> String {
        guard let colon = file.firstIndex(of: ":"), !file[..<colon].contains("/") else { return file }
        return String(file[file.index(after: colon)...])
    }

    /// `_tt_get_file_partition`.
    static func partition(ofFile file: String) -> String { NetworkPath.locate(localPath(file)).mountPoint }

    /// `_tt_get_object_partition`: `key:NFS:host:partition`.
    static func partition(ofObject objid: String) -> String {
        let fields = objid.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false)
        return fields.count == 4 ? String(fields[3]) : ""
    }

    /// `_tt_make_equivalent_object_id`.
    static func objid(_ objid: String, movedTo partition: String) -> String {
        guard let colon = objid.lastIndex(of: ":") else { return objid }
        return objid[...colon] + partition
    }

    static func isDirectory(_ file: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: localPath(file), isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// `_tt_get_file_access`: the owner of the file itself when it exists.
    static func fileAccess(_ file: String, asked: TtDatabaseAccess, _ caller: DatabaseCaller) -> TtDatabaseAccess {
        var info = stat()
        if stat(localPath(file), &info) == 0 {
            return TtDatabaseAccess(user: info.st_uid, group: info.st_gid, mode: .max)
        }
        return caller.access(mode: asked.mode)
    }

    static func unixAccess(_ file: String) -> TtDatabaseAccess? {
        var info = stat()
        guard stat(localPath(file), &info) == 0 else { return nil }
        return TtDatabaseAccess(user: info.st_uid, group: info.st_gid, mode: UInt32(info.st_mode))
    }

    // MARK: - serving

    public func serve(_ socket: StreamSocket) {
        defer { socket.close() }
        while let record = try? RPCRecord.read(from: socket) {
            guard let reply = handle(record) else { continue }
            guard (try? socket.writeRecord(reply)) != nil else { break }
        }
    }

    /// Procedures that run without a credential (`db_server_svc.C`).
    private static let open: Set<UInt32> = [0, 1, 101, 102, 129, 130]

    public func handle(_ record: [UInt8]) -> [UInt8]? {
        guard let call = try? RPCCall.parse(record) else { return nil }
        guard call.program == TtDatabaseProtocol.program else {
            return RPCReply.accepted(xid: call.xid, status: .programUnavailable)
        }
        guard call.version == TtDatabaseProtocol.version else {
            return RPCReply.accepted(xid: call.xid, status: .programMismatch, low: 1, high: 1)
        }
        let caller = Self.caller(of: call)
        guard caller != nil || Self.open.contains(call.procedure) else {
            return RPCReply.authError(xid: call.xid, .tooWeak)
        }
        guard let procedure = TtDatabaseProcedure(rawValue: call.procedure) else {
            // 2...24 handed out raw NetISAM files to pre-1.1 clients.
            return RPCReply.accepted(xid: call.xid, status: .procedureUnavailable)
        }
        var r = XDRReader(Array(call.arguments))
        var w = XDRWriter()
        do {
            try perform(procedure, &r, &w, caller ?? .nobody)
        } catch {
            return RPCReply.accepted(xid: call.xid, status: .garbageArguments)
        }
        return RPCReply.success(xid: call.xid, results: w.bytes)
    }

    /// The AUTH_UNIX credential: stamp, machine, uid, gid, groups.
    static func caller(of call: RPCCall) -> DatabaseCaller? {
        guard call.credentialFlavor == RPCAuthFlavor.unix.rawValue else { return nil }
        var r = XDRReader(call.credential)
        guard (try? r.uint()) != nil, (try? r.opaque()) != nil,
              let uid = try? r.uint(), let gid = try? r.uint(),
              let groups = try? r.list({ try $0.uint() }) else { return nil }
        return DatabaseCaller(uid: uid, gid: gid, groups: Set(groups))
    }

    // MARK: - procedures

    private func outcome(_ body: () throws -> Void) -> TtDatabaseResult {
        do {
            try body()
            return .ok
        } catch let result as TtDatabaseResult {
            return result
        } catch {
            return .corrupt
        }
    }

    private func fileDatabase(_ file: String) throws -> PartitionDatabase {
        try database(Self.partition(ofFile: file))
    }

    private func objectDatabase(_ objid: String) throws -> PartitionDatabase {
        try database(Self.partition(ofObject: objid))
    }

    private static func screened(_ properties: [TtDatabaseProperty]) -> [TtDatabaseProperty] {
        properties.filter { !PartitionDatabase.special.contains($0.name) }
    }

    private func perform(_ procedure: TtDatabaseProcedure, _ r: inout XDRReader, _ w: inout XDRWriter,
                         _ caller: DatabaseCaller) throws {
        switch procedure {
        case .null:
            break

        case .oldMinimumAuthLevel:
            w.int(Int32(RPCAuthFlavor.unix.rawValue))

        case .minimumAuthLevel:
            w.int(Int32(RPCAuthFlavor.unix.rawValue))
            w.enum(TtDatabaseResult.ok)

        case .filePartition:
            let file = try r.cString()
            // `_tt_get_local_path`: the real path here and its partition.
            let local = NetworkPath.real(Self.localPath(file))
            let host = NetworkPath.isNetwork(file) ? NetworkPath.host(of: file) : LocalHost.name
            w.cString(NetworkPath.locate(local).mountPoint)
            w.cString(host == LocalHost.name ? host + ":" + local : file)
            w.enum(TtDatabaseResult.ok)

        case .createFile:
            let file = try r.cString(), properties = try r.properties(), asked = try TtDatabaseAccess.decode(from: &r)
            var level: Int32 = -1
            let result = outcome {
                let db = try fileDatabase(file)
                let access = Self.fileAccess(file, asked: asked, caller)
                try db.transaction {
                    try db.createFile(file, access: access)
                    if !properties.isEmpty { try db.setFileProperties(file, properties, caller) }
                    level = db.bumpFileLevel(file)
                }
            }
            w.int(level)
            w.enum(result)

        case .createObject:
            let file = try r.cString(), objid = try r.cString(), otype = try r.cString()
            let properties = Self.screened(try r.properties()), asked = try TtDatabaseAccess.decode(from: &r)
            var level: Int32 = -1
            let result = outcome {
                let db = try objectDatabase(objid)
                let fileAccess = Self.fileAccess(file, asked: asked, caller)
                try db.transaction {
                    do {
                        _ = try db.objectProperty(objid, TtDatabaseProtocol.forwardPointerProperty, caller)
                        try? db.removeObject(objid, caller) // a forward pointer gives way
                    } catch TtDatabaseResult.noSuchProperty {
                        throw TtDatabaseResult.objectExists
                    } catch TtDatabaseResult.noSuchObject {}
                    try db.createObject(objid, file: file, objectAccess: caller.access(mode: asked.mode),
                                        fileAccess: fileAccess, caller)
                    if !properties.isEmpty { try db.setObjectProperties(objid, properties, caller) }
                    try db.setObjectProperty(objid, TtDatabaseProperty(TtDatabaseProtocol.typeProperty, text: otype), caller)
                    level = db.bumpObjectLevel(objid)
                }
            }
            w.int(level)
            w.enum(result)

        case .removeFile:
            let file = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            w.enum(outcome {
                let db = try fileDatabase(file)
                try db.transaction {
                    let children = db.children(of: file)
                    guard !children.isEmpty else { throw TtDatabaseResult.noSuchFile }
                    for child in children { try db.removeFile(child, caller) }
                }
            })

        case .removeObject:
            let objid = try r.cString(), target = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            w.enum(outcome {
                let db = try objectDatabase(objid)
                try db.transaction {
                    try db.removeObject(objid, caller)
                    guard !target.isEmpty else { return }
                    try db.createObject(objid, file: "", objectAccess: .open, fileAccess: .open, caller)
                    try db.setObjectProperty(objid, TtDatabaseProperty(TtDatabaseProtocol.forwardPointerProperty,
                                                                       text: target), caller)
                }
            })

        case .moveFile:
            let file = try r.cString(), target = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            w.enum(outcome { try move(file, to: target, caller) })

        case .setFileProperties:
            let file = try r.cString(), properties = try r.properties()
            _ = try TtDatabaseAccess.decode(from: &r)
            fileChange(file, &w) { db in
                guard !properties.isEmpty else { throw TtDatabaseResult.illegalProperty }
                try db.setFileProperties(file, properties, caller)
            }

        case .setFileProperty:
            let file = try r.cString(), property = try TtDatabaseProperty.decode(from: &r)
            _ = try TtDatabaseAccess.decode(from: &r)
            fileChange(file, &w) { db in try db.setFileProperty(file, try Self.named(property), caller) }

        case .addFileProperty:
            let file = try r.cString(), property = try TtDatabaseProperty.decode(from: &r), unique = try r.bool()
            _ = try TtDatabaseAccess.decode(from: &r)
            fileChange(file, &w) { db in try db.addFileProperty(file, try Self.named(property), unique: unique, caller) }

        case .deleteFileProperty:
            let file = try r.cString(), property = try TtDatabaseProperty.decode(from: &r)
            _ = try TtDatabaseAccess.decode(from: &r)
            fileChange(file, &w) { db in try db.deleteFileProperty(file, try Self.named(property), caller) }

        case .fileProperty:
            let file = try r.cString(), name = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            let known = try r.int()
            var property = TtDatabaseProperty(name), level: Int32 = -1
            let result = outcome {
                let db = try fileDatabase(file)
                try db.transaction {
                    level = try db.fileLevel(file, caller)
                    if level > known { property = try db.fileProperty(file, name, caller) }
                }
            }
            property.encode(to: &w)
            w.int(level)
            w.enum(result)

        case .fileProperties:
            let file = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            let known = try r.int()
            var properties: [TtDatabaseProperty] = [], level: Int32 = -1
            let result = outcome {
                let db = try fileDatabase(file)
                try db.transaction {
                    level = try db.fileLevel(file, caller)
                    if level > known { properties = try db.fileProperties(file, caller) }
                }
            }
            w.properties(properties)
            w.int(level)
            w.enum(result)

        case .fileObjects:
            let file = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            let known = try r.int()
            var objids: [String] = []
            let result = outcome {
                let db = try fileDatabase(file)
                objids = try db.transaction { try db.fileObjects(file, caller) }
            }
            w.list(objids) { $0.cString($1) }
            w.int(known &+ 1)
            w.enum(result)

        case .setFileAccess:
            let file = try r.cString(), asked = try TtDatabaseAccess.decode(from: &r)
            _ = try TtDatabaseAccess.decode(from: &r)
            w.enum(outcome {
                let db = try fileDatabase(file)
                try db.transaction {
                    var access = asked
                    if access.user == .max || access.group == .max || access.mode == .max {
                        let current = try db.fileAccess(file, caller)
                        Self.fill(&access, from: current)
                    }
                    try db.setFileAccess(file, access, caller)
                }
            })

        case .fileAccess:
            let file = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            var access = TtDatabaseAccess(user: 0, group: 0, mode: 0)
            let result = outcome {
                let db = try fileDatabase(file)
                access = try db.transaction { try db.fileAccess(file, caller) }
            }
            access.encode(to: &w)
            w.enum(result)

        case .setObjectProperties:
            let objid = try r.cString(), properties = Self.screened(try r.properties())
            _ = try TtDatabaseAccess.decode(from: &r)
            _ = try r.int()
            objectChange(objid, &w, caller) { db in
                guard !properties.isEmpty else { throw TtDatabaseResult.illegalProperty }
                try db.setObjectProperties(objid, properties, caller)
            }

        case .setObjectProperty:
            let objid = try r.cString(), property = try TtDatabaseProperty.decode(from: &r)
            _ = try TtDatabaseAccess.decode(from: &r)
            _ = try r.int()
            objectChange(objid, &w, caller) { db in try db.setObjectProperty(objid, try Self.named(property), caller) }

        case .addObjectProperty:
            let objid = try r.cString(), property = try TtDatabaseProperty.decode(from: &r), unique = try r.bool()
            _ = try TtDatabaseAccess.decode(from: &r)
            _ = try r.int()
            objectChange(objid, &w, caller) { db in
                try db.addObjectProperty(objid, try Self.named(property), unique: unique, caller)
            }

        case .deleteObjectProperty:
            let objid = try r.cString(), property = try TtDatabaseProperty.decode(from: &r)
            _ = try TtDatabaseAccess.decode(from: &r)
            _ = try r.int()
            objectChange(objid, &w, caller, answering: true) { db in
                try db.deleteObjectProperty(objid, try Self.named(property), caller)
            }

        case .objectProperty:
            let objid = try r.cString(), name = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            let known = try r.int()
            var property = TtDatabaseProperty(name), level: Int32 = -1
            let result = outcome {
                let db = try objectDatabase(objid)
                try db.transaction {
                    level = try db.objectLevel(objid, caller)
                    if level > known { property = try db.objectProperty(objid, name, caller) }
                }
            }
            property.encode(to: &w)
            w.cString("")
            w.int(level)
            w.enum(result)

        case .objectProperties:
            let objid = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            let known = try r.int()
            var properties: [TtDatabaseProperty] = [], level: Int32 = -1
            let result = outcome {
                let db = try objectDatabase(objid)
                try db.transaction {
                    level = try db.objectLevel(objid, caller)
                    if level > known { properties = try db.objectProperties(objid, caller) }
                }
            }
            w.properties(properties)
            w.cString("")
            w.int(level)
            w.enum(result)

        case .setObjectType:
            let objid = try r.cString(), otype = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            w.enum(outcome {
                let db = try objectDatabase(objid)
                try db.transaction {
                    try db.setObjectProperty(objid, TtDatabaseProperty(TtDatabaseProtocol.typeProperty, text: otype), caller)
                }
            })

        case .objectType:
            let objid = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            var otype = ""
            let result = outcome {
                let db = try objectDatabase(objid)
                do {
                    let property = try db.transaction { try db.objectProperty(objid, TtDatabaseProtocol.typeProperty, caller) }
                    otype = String(decoding: (property.values.first ?? []).prefix { $0 != 0 }, as: UTF8.self)
                } catch TtDatabaseResult.noSuchProperty {
                    throw TtDatabaseResult.noOtype
                }
            }
            w.cString(otype)
            w.enum(result)

        case .setObjectFile:
            let objid = try r.cString(), file = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            w.enum(outcome {
                let db = try objectDatabase(objid)
                try db.transaction { try db.setObjectFile(objid, file, caller) }
            })

        case .objectFile:
            let objid = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            var file = ""
            let result = outcome {
                let db = try objectDatabase(objid)
                file = try db.transaction { try db.objectFile(objid, caller) }
            }
            w.cString(file)
            w.enum(result)

        case .setObjectAccess:
            let objid = try r.cString(), asked = try TtDatabaseAccess.decode(from: &r)
            _ = try TtDatabaseAccess.decode(from: &r)
            w.enum(outcome {
                let db = try objectDatabase(objid)
                try db.transaction {
                    var access = asked
                    if access.user == .max || access.group == .max || access.mode == .max {
                        Self.fill(&access, from: try db.objectAccess(objid, caller))
                    }
                    try db.setObjectAccess(objid, access, caller)
                }
            })

        case .objectAccess:
            let objid = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            var access = TtDatabaseAccess(user: 0, group: 0, mode: 0)
            let result = outcome {
                let db = try objectDatabase(objid)
                access = try db.transaction { try db.objectAccess(objid, caller) }
            }
            access.encode(to: &w)
            w.enum(result)

        case .isFileInDatabase:
            let file = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            var directory = false
            let result = outcome {
                let db = try fileDatabase(file)
                do {
                    _ = try db.transaction { try db.fileAccess(file, caller) }
                } catch TtDatabaseResult.accessDenied {}
                directory = Self.isDirectory(file)
            }
            w.bool(directory)
            w.enum(result)

        case .isObjectInDatabase:
            let objid = try r.cString()
            _ = try TtDatabaseAccess.decode(from: &r)
            var target = ""
            let result = outcome {
                let db = try objectDatabase(objid)
                try db.transaction {
                    let file = try db.objectFile(objid, caller)
                    guard file == PartitionDatabase.forwardFile else { return }
                    let pointer = try db.objectProperty(objid, TtDatabaseProtocol.forwardPointerProperty, caller)
                    target = String(decoding: (pointer.values.first ?? []).prefix { $0 != 0 }, as: UTF8.self)
                    throw TtDatabaseResult.forwardPointer
                }
            }
            w.cString(target)
            w.enum(result)

        case .queueMessage:
            let file = try r.cString(), ptypes = try r.list { try $0.cString() }, body = try r.opaque()
            w.enum(outcome {
                guard !body.isEmpty else { throw TtDatabaseResult.illegalMessage }
                let db = try fileDatabase(file)
                let owner = Self.unixAccess(file)
                try db.transaction {
                    if !db.hasFile(file) { try db.createFile(file, access: owner ?? caller.access(mode: 0o644)) }
                    if let owner { db.adoptAccess(file, owner) }
                    try db.queue(body, for: ptypes, on: file, caller)
                    db.bumpFileLevel(file)
                }
            })

        case .dequeueMessages:
            let file = try r.cString(), ptypes = try r.list { try $0.cString() }
            var messages: [[UInt8]] = []
            let result = outcome {
                let db = try fileDatabase(file)
                let owner = Self.unixAccess(file)
                try db.transaction {
                    guard db.hasFile(file) else { return }
                    if let owner { db.adoptAccess(file, owner) }
                    messages = try db.dequeue(for: ptypes, on: file, caller)
                    if !messages.isEmpty { db.bumpFileLevel(file) }
                }
            }
            w.list(messages) { $0.opaque($1) }
            w.enum(result)

        case .fileToNetfile, .netfileToFile:
            let name = try r.cString()
            var mapped = "", status = TtStatus.ok
            let result = outcome {
                do {
                    mapped = procedure == .fileToNetfile ? try NetworkFileName.make(name) : try NetworkFileName.path(name)
                } catch {
                    status = (error as? TtStatus) ?? .errNetFile
                    throw TtDatabaseResult.illegalFile
                }
            }
            w.cString(mapped)
            w.enum(result)
            w.int(status.rawValue)

        case .allSessions:
            let cursor = try r.list { try $0.int() }
            let start = Int(String(decoding: cursor.map { UInt8(truncatingIfNeeded: $0) }, as: UTF8.self)) ?? 0
            let all = allSessions()
            let page = Array(all.dropFirst(start).prefix(100))
            let next = start + page.count < all.count ? Array(String(start + page.count).utf8) : []
            w.list(next) { $0.int(Int32($1)) }
            w.list(page) { $0.cString($1) }

        case .garbageCollect:
            let worker = Thread { [weak self] in self?.collectGarbage() }
            worker.stackSize = 512 << 10
            worker.start()
            w.int(TtStatus.ok.rawValue)

        case .deleteSession:
            let session = try r.cString()
            deleteSession(session)
            w.int(TtStatus.ok.rawValue)
        }
    }

    private static func named(_ property: TtDatabaseProperty) throws -> TtDatabaseProperty {
        guard !property.name.isEmpty else { throw TtDatabaseResult.illegalProperty }
        return property
    }

    private static func fill(_ access: inout TtDatabaseAccess, from current: TtDatabaseAccess) {
        if access.user == .max { access.user = current.user }
        if access.group == .max { access.group = current.group }
        if access.mode == .max { access.mode = current.mode }
    }

    /// Changes a file's properties and answers the new cache level.
    private func fileChange(_ file: String, _ w: inout XDRWriter, _ body: (PartitionDatabase) throws -> Void) {
        var level: Int32 = -1
        let result = outcome {
            let db = try fileDatabase(file)
            try db.transaction {
                try body(db)
                level = db.bumpFileLevel(file)
            }
        }
        w.int(level)
        w.enum(result)
    }

    /// Changes an object's properties. As with the original server the last
    /// writer wins: an older cache level is no conflict.
    private func objectChange(_ objid: String, _ w: inout XDRWriter, _ caller: DatabaseCaller, answering: Bool = false,
                              _ body: (PartitionDatabase) throws -> Void) {
        var level: Int32 = -1
        var properties: [TtDatabaseProperty] = []
        let result = outcome {
            let db = try objectDatabase(objid)
            try db.transaction {
                _ = try db.objectLevel(objid, caller)
                try body(db)
                level = db.bumpObjectLevel(objid)
                if answering { properties = try db.objectProperties(objid, caller) }
            }
        }
        w.properties(properties)
        w.cString("")
        w.int(level)
        w.enum(result)
    }

    /// `_tt_move_file_1`: within a partition the records are renamed; to
    /// another partition the file and its objects are copied and the old
    /// objects leave forward pointers behind.
    private func move(_ file: String, to target: String, _ caller: DatabaseCaller) throws {
        guard file != target else { throw TtDatabaseResult.sameFile }
        let partition = Self.partition(ofFile: file), newPartition = Self.partition(ofFile: target)
        let db = try database(partition)
        if partition == newPartition {
            try db.transaction {
                let children = db.children(of: file)
                guard !children.isEmpty else { throw TtDatabaseResult.noSuchFile }
                for child in children {
                    try db.renameFile(child, to: child == file ? target : target + child.dropFirst(file.count), caller)
                }
            }
            return
        }
        guard !Self.isDirectory(file) else { throw TtDatabaseResult.illegalFile }
        typealias Moving = (objid: String, access: TtDatabaseAccess, properties: [TtDatabaseProperty])
        let (access, properties, objects): (TtDatabaseAccess, [TtDatabaseProperty], [Moving]) = try db.transaction {
            let objects = try db.fileObjects(file, caller).map {
                ($0, try db.objectAccess($0, caller), try db.objectProperties($0, caller))
            }
            return (try db.fileAccess(file, caller), try db.fileProperties(file, caller), objects)
        }
        let newDB = try database(newPartition)
        try newDB.transaction {
            try newDB.createFile(target, access: access)
            try newDB.setFileProperties(target, properties, caller)
            for object in objects {
                let objid = Self.objid(object.objid, movedTo: newPartition)
                try newDB.createObject(objid, file: target, objectAccess: object.access, fileAccess: object.access, caller)
                try newDB.setObjectProperties(objid, object.properties, caller)
            }
        }
        try db.transaction {
            try db.removeFile(file, caller)
            for object in objects {
                try db.createObject(object.objid, file: "", objectAccess: .open, fileAccess: .open, caller)
                try db.setObjectProperty(object.objid, TtDatabaseProperty(TtDatabaseProtocol.forwardPointerProperty,
                                                                          text: Self.objid(object.objid, movedTo: newPartition)), caller)
            }
        }
    }

    // MARK: - sessions

    public func allSessions() -> [String] {
        var found: Set<String> = []
        for db in openDatabases { found.formUnion(db.transaction { db.sessions() }) }
        return found.sorted()
    }

    public func deleteSession(_ session: String) {
        for db in openDatabases { db.transaction { db.deleteSession(session) } }
    }

    /// `_tt_garbage_collect`: forgets the sessions that no longer run.
    public func collectGarbage() {
        guard collecting.try() else { return }
        defer { collecting.unlock() }
        for session in allSessions() where !ClientSession.isAlive(session) {
            log("forgetting session \(session)")
            deleteSession(session)
        }
        flush()
    }
}
