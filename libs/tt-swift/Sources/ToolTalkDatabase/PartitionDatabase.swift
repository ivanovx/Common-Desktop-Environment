// The database of one file system partition (bin/ttdbserverd/
// tt_db_server_db.C). The original keeps four NetISAM tables in
// <partition>/TT_DB; this one keeps the same records as one JSON document
// in <partition>/TT_DB/tt-swift.json, written atomically shortly after a
// change. Each partition has its own lock, so partitions work in parallel.

import Foundation
import ToolTalkCore

/// Who is calling: from the AUTH_UNIX credential of the request.
public struct DatabaseCaller: Sendable {
    public var uid: UInt32
    public var gid: UInt32
    public var groups: Set<UInt32>

    public init(uid: UInt32, gid: UInt32, groups: Set<UInt32>) {
        self.uid = uid
        self.gid = gid
        self.groups = groups
    }

    public static let nobody = DatabaseCaller(uid: 65534, gid: 65534, groups: [])

    /// `_tt_get_real_rpc_access`: the caller's ids with the mode asked for.
    public func access(mode: UInt32) -> TtDatabaseAccess { TtDatabaseAccess(user: uid, group: gid, mode: mode) }
}

typealias Properties = [String: [Data]]

extension Properties {
    func sorted() -> [TtDatabaseProperty] {
        keys.sorted().map { TtDatabaseProperty($0, self[$0]!.map { [UInt8]($0) }) }
    }
}

public final class PartitionDatabase: @unchecked Sendable {
    public static let forwardFile = ":.TT_DB_FORWARD_POINTER_FILE"
    static let special: Set<String> = [TtDatabaseProtocol.modificationProperty, TtDatabaseProtocol.typeProperty]

    struct Queued: Codable {
        var ptypes: [String]
        var body: Data
    }

    struct FileEntry: Codable {
        var access: TtDatabaseAccess?
        var properties: Properties = [:]
        var queue: [Queued] = []
    }

    struct ObjectEntry: Codable {
        var file: String
        var access: TtDatabaseAccess?
        var properties: Properties = [:]
    }

    struct State: Codable {
        var files: [String: FileEntry] = [:]
        /// By object key, the first field of an objid.
        var objects: [String: ObjectEntry] = [:]
    }

    public let partition: String
    public let storePath: String
    private let checking: Bool
    private let lock = NSLock()
    private var state = State()
    private var dirty = false
    private var saveScheduled = false

    init(partition: String, storePath: String, checking: Bool) throws {
        self.partition = partition
        self.storePath = storePath
        self.checking = checking
        let directory = (storePath as NSString).deletingLastPathComponent
        do {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o755])
        } catch { throw TtDatabaseResult.openFailed }
        if let data = FileManager.default.contents(atPath: storePath) {
            guard let loaded = try? JSONDecoder().decode(State.self, from: data) else { throw TtDatabaseResult.corrupt }
            state = loaded
        } else if access(directory, W_OK) != 0 {
            throw TtDatabaseResult.openFailed
        }
    }

    // MARK: - transactions

    /// Runs `body` alone on this partition; a change is saved soon after.
    func transaction<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer {
            if dirty && !saveScheduled {
                saveScheduled = true
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.flush() }
            }
            lock.unlock()
        }
        return try body()
    }

    /// Writes the partition now if it changed.
    public func flush() {
        lock.lock()
        defer { lock.unlock() }
        saveScheduled = false
        guard dirty else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(state) else { return }
        let temporary = storePath + ".new"
        guard FileManager.default.createFile(atPath: temporary, contents: data, attributes: [.posixPermissions: 0o600]),
              rename(temporary, storePath) == 0 else { return }
        dirty = false
    }

    private func changed() { dirty = true }

    // MARK: - access (`verifyAccess`)

    private func verify(_ stored: TtDatabaseAccess?, _ caller: DatabaseCaller, write: Bool = false,
                        userOnly: Bool = false) throws {
        guard let stored else { throw TtDatabaseResult.noAccessInfo }
        if !checking || caller.uid == 0 || stored.user == .max || stored.user == caller.uid { return }
        if !userOnly {
            if stored.mode == .max { return }
            // Unlike the original, reading rights do not grant writing.
            let bits: UInt32 = write ? 0o2 : 0o4
            let inGroup = stored.group == .max || stored.group == caller.gid || caller.groups.contains(stored.group)
            if inGroup && stored.mode & (bits << 3) != 0 { return }
            if stored.mode & bits != 0 { return }
        }
        throw TtDatabaseResult.accessDenied
    }

    // MARK: - files

    func hasFile(_ file: String) -> Bool { state.files[file] != nil }

    private func entry(_ file: String) throws -> FileEntry {
        guard let entry = state.files[file] else { throw TtDatabaseResult.noSuchFile }
        return entry
    }

    func createFile(_ file: String, access: TtDatabaseAccess) throws {
        guard state.files[file] == nil else { throw TtDatabaseResult.fileExists }
        state.files[file] = FileEntry(access: access)
        changed()
    }

    func fileAccess(_ file: String, _ caller: DatabaseCaller) throws -> TtDatabaseAccess {
        let entry = try entry(file)
        try verify(entry.access, caller)
        guard let access = entry.access else { throw TtDatabaseResult.noAccessInfo }
        return access
    }

    func setFileAccess(_ file: String, _ access: TtDatabaseAccess, _ caller: DatabaseCaller) throws {
        let entry = try entry(file)
        do { try verify(entry.access, caller, write: true, userOnly: true) } catch TtDatabaseResult.noAccessInfo {}
        state.files[file]!.access = access
        changed()
    }

    /// Unchecked: the queue functions take the owner from the file itself.
    func adoptAccess(_ file: String, _ access: TtDatabaseAccess) {
        guard state.files[file] != nil, state.files[file]!.access != access else { return }
        state.files[file]!.access = access
        changed()
    }

    func fileProperty(_ file: String, _ name: String, _ caller: DatabaseCaller) throws -> TtDatabaseProperty {
        let entry = try entry(file)
        try verify(entry.access, caller)
        guard let values = entry.properties[name] else { throw TtDatabaseResult.noSuchProperty }
        return TtDatabaseProperty(name, values.map { [UInt8]($0) })
    }

    func fileProperties(_ file: String, _ caller: DatabaseCaller) throws -> [TtDatabaseProperty] {
        let entry = try entry(file)
        try verify(entry.access, caller)
        return entry.properties.sorted()
    }

    private func writableFile(_ file: String, _ caller: DatabaseCaller) throws {
        try verify(try entry(file).access, caller, write: true)
    }

    func setFileProperty(_ file: String, _ property: TtDatabaseProperty, _ caller: DatabaseCaller) throws {
        try writableFile(file, caller)
        Self.set(&state.files[file]!.properties, property)
        changed()
    }

    func setFileProperties(_ file: String, _ properties: [TtDatabaseProperty], _ caller: DatabaseCaller) throws {
        try writableFile(file, caller)
        Self.replace(&state.files[file]!.properties, properties)
        changed()
    }

    func addFileProperty(_ file: String, _ property: TtDatabaseProperty, unique: Bool, _ caller: DatabaseCaller) throws {
        try writableFile(file, caller)
        Self.add(&state.files[file]!.properties, property, unique: unique)
        changed()
    }

    func deleteFileProperty(_ file: String, _ property: TtDatabaseProperty, _ caller: DatabaseCaller) throws {
        try writableFile(file, caller)
        try Self.delete(&state.files[file]!.properties, property)
        changed()
    }

    func fileObjects(_ file: String, _ caller: DatabaseCaller) throws -> [String] {
        try verify(try entry(file).access, caller)
        return state.objects.filter { $0.value.file == file }.keys.sorted()
            .map { TtObjectID.make(key: $0, host: LocalHost.name, partition: partition) }
    }

    /// `getFileChildren`: the file itself, else every file below it.
    func children(of file: String) -> [String] {
        if state.files[file] != nil { return [file] }
        let root = file.hasSuffix("/") ? file : file + "/"
        return state.files.keys.filter { $0.hasPrefix(root) }.sorted()
    }

    func removeFile(_ file: String, _ caller: DatabaseCaller) throws {
        try verify(try entry(file).access, caller, write: true, userOnly: true)
        for objid in try fileObjects(file, caller) { try removeObject(objid, caller) }
        state.files[file] = nil
        changed()
    }

    /// `setFileFile`: the file's objects stay with it.
    func renameFile(_ file: String, to target: String, _ caller: DatabaseCaller) throws {
        guard file != target else { throw TtDatabaseResult.sameFile }
        let moving = try entry(file)
        try verify(moving.access, caller, write: true)
        if state.files[target] != nil { try removeFile(target, caller) }
        state.files[file] = nil
        state.files[target] = moving
        for (key, object) in state.objects where object.file == file { state.objects[key]!.file = target }
        changed()
    }

    // MARK: - cache levels (`_MODIFICATION_DATE`, a native int)

    private static func level(_ properties: Properties) -> Int32? {
        guard let bytes = properties[TtDatabaseProtocol.modificationProperty]?.first, bytes.count >= 4 else { return nil }
        return bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
    }

    private static func store(_ level: Int32, in properties: inout Properties) {
        properties[TtDatabaseProtocol.modificationProperty] = [withUnsafeBytes(of: level) { Data($0) }]
    }

    func fileLevel(_ file: String, _ caller: DatabaseCaller) throws -> Int32 {
        try verify(try entry(file).access, caller)
        if let level = Self.level(state.files[file]!.properties) { return level }
        return bumpFileLevel(file)
    }

    @discardableResult
    func bumpFileLevel(_ file: String) -> Int32 {
        guard state.files[file] != nil else { return -1 }
        let level = Self.level(state.files[file]!.properties).map { $0 &+ 1 } ?? 0
        Self.store(level, in: &state.files[file]!.properties)
        changed()
        return level
    }

    func objectLevel(_ objid: String, _ caller: DatabaseCaller) throws -> Int32 {
        let key = TtObjectID.key(of: objid)
        try verifyObject(key, caller)
        if let level = Self.level(state.objects[key]!.properties) { return level }
        return bumpObjectLevel(objid)
    }

    @discardableResult
    func bumpObjectLevel(_ objid: String) -> Int32 {
        let key = TtObjectID.key(of: objid)
        guard state.objects[key] != nil else { return -1 }
        let level = Self.level(state.objects[key]!.properties).map { $0 &+ 1 } ?? 0
        Self.store(level, in: &state.objects[key]!.properties)
        changed()
        return level
    }

    // MARK: - objects

    /// `verifyObjectAccess`.
    private func verifyObject(_ key: String, _ caller: DatabaseCaller, write: Bool = false, userOnly: Bool = false) throws {
        guard let object = state.objects[key] else { throw TtDatabaseResult.noSuchObject }
        try verify(object.access, caller, write: write, userOnly: userOnly)
    }

    func hasObject(_ objid: String) -> Bool { state.objects[TtObjectID.key(of: objid)] != nil }

    /// An empty `file` means the forward pointer file, open to anyone.
    func createObject(_ objid: String, file: String, objectAccess: TtDatabaseAccess, fileAccess: TtDatabaseAccess,
                      _ caller: DatabaseCaller) throws {
        let realFile = file.isEmpty ? Self.forwardFile : file
        if state.files[realFile] == nil {
            try createFile(realFile, access: file.isEmpty ? TtDatabaseAccess(user: 0, group: 0, mode: .max) : fileAccess)
        }
        if !file.isEmpty { try verify(state.files[realFile]!.access, caller, write: true) }
        let key = TtObjectID.key(of: objid)
        guard state.objects[key] == nil else { throw TtDatabaseResult.objectExists }
        state.objects[key] = ObjectEntry(file: realFile, access: objectAccess)
        changed()
    }

    func removeObject(_ objid: String, _ caller: DatabaseCaller) throws {
        let key = TtObjectID.key(of: objid)
        guard let object = state.objects[key] else { throw TtDatabaseResult.noSuchObject }
        // `verifyUserOnlyObjectAccess`: the owner of the object or of its file.
        do {
            try verify(object.access, caller, write: true, userOnly: true)
        } catch {
            guard let file = state.files[object.file] else { throw error }
            try verify(file.access, caller, write: true, userOnly: true)
        }
        state.objects[key] = nil
        changed()
    }

    func objectProperty(_ objid: String, _ name: String, _ caller: DatabaseCaller) throws -> TtDatabaseProperty {
        let key = TtObjectID.key(of: objid)
        try verifyObject(key, caller)
        guard let values = state.objects[key]!.properties[name] else { throw TtDatabaseResult.noSuchProperty }
        return TtDatabaseProperty(name, values.map { [UInt8]($0) })
    }

    func objectProperties(_ objid: String, _ caller: DatabaseCaller) throws -> [TtDatabaseProperty] {
        let key = TtObjectID.key(of: objid)
        try verifyObject(key, caller)
        return state.objects[key]!.properties.sorted()
    }

    private func writableObject(_ objid: String, _ caller: DatabaseCaller) throws -> String {
        let key = TtObjectID.key(of: objid)
        try verifyObject(key, caller, write: true)
        changed()
        return key
    }

    func setObjectProperty(_ objid: String, _ property: TtDatabaseProperty, _ caller: DatabaseCaller) throws {
        let key = try writableObject(objid, caller)
        Self.set(&state.objects[key]!.properties, property)
    }

    func setObjectProperties(_ objid: String, _ properties: [TtDatabaseProperty], _ caller: DatabaseCaller) throws {
        let key = try writableObject(objid, caller)
        Self.replace(&state.objects[key]!.properties, properties)
    }

    func addObjectProperty(_ objid: String, _ property: TtDatabaseProperty, unique: Bool, _ caller: DatabaseCaller) throws {
        let key = try writableObject(objid, caller)
        Self.add(&state.objects[key]!.properties, property, unique: unique)
    }

    func deleteObjectProperty(_ objid: String, _ property: TtDatabaseProperty, _ caller: DatabaseCaller) throws {
        let key = try writableObject(objid, caller)
        try Self.delete(&state.objects[key]!.properties, property)
    }

    func objectFile(_ objid: String, _ caller: DatabaseCaller) throws -> String {
        let key = TtObjectID.key(of: objid)
        try verifyObject(key, caller)
        return state.objects[key]!.file
    }

    func setObjectFile(_ objid: String, _ file: String, _ caller: DatabaseCaller) throws {
        let key = TtObjectID.key(of: objid)
        try verifyObject(key, caller, write: true)
        let object = state.objects[key]!
        guard object.file != file else { throw TtDatabaseResult.sameObject }
        if state.files[file] == nil {
            guard let access = object.access else { throw TtDatabaseResult.noAccessInfo }
            try createFile(file, access: access)
        }
        state.objects[key]!.file = file
        changed()
    }

    func objectAccess(_ objid: String, _ caller: DatabaseCaller) throws -> TtDatabaseAccess {
        let key = TtObjectID.key(of: objid)
        try verifyObject(key, caller)
        guard let access = state.objects[key]!.access else { throw TtDatabaseResult.noAccessInfo }
        return access
    }

    func setObjectAccess(_ objid: String, _ access: TtDatabaseAccess, _ caller: DatabaseCaller) throws {
        let key = TtObjectID.key(of: objid)
        do { try verifyObject(key, caller, write: true, userOnly: true) } catch TtDatabaseResult.noAccessInfo {}
        state.objects[key]!.access = access
        changed()
    }

    // MARK: - queued messages

    func queue(_ body: [UInt8], for ptypes: [String], on file: String, _ caller: DatabaseCaller) throws {
        try verify(try entry(file).access, caller)
        state.files[file]!.queue.append(Queued(ptypes: ptypes, body: Data(body)))
        changed()
    }

    /// Hands out every message one of `ptypes` waits for; a message goes
    /// when no ptype waits for it any more.
    func dequeue(for ptypes: [String], on file: String, _ caller: DatabaseCaller) throws -> [[UInt8]] {
        try verify(try entry(file).access, caller)
        let wanted = Set(ptypes)
        var delivered: [[UInt8]] = []
        var kept: [Queued] = []
        for var message in state.files[file]!.queue {
            let before = message.ptypes.count
            message.ptypes.removeAll { wanted.contains($0) }
            if message.ptypes.count != before { delivered.append([UInt8](message.body)) }
            if !message.ptypes.isEmpty { kept.append(message) }
        }
        if !delivered.isEmpty {
            state.files[file]!.queue = kept
            changed()
        }
        return delivered
    }

    // MARK: - sessions joined to files

    func sessions() -> Set<String> {
        var found: Set<String> = []
        for entry in state.files.values {
            for value in entry.properties[TtDatabaseProtocol.sessionProperty] ?? [] {
                found.insert(String(decoding: value.prefix { $0 != 0 }, as: UTF8.self))
            }
        }
        return found
    }

    func deleteSession(_ session: String) {
        for (file, entry) in state.files {
            guard let values = entry.properties[TtDatabaseProtocol.sessionProperty] else { continue }
            let left = values.filter { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) != session }
            guard left.count != values.count else { continue }
            state.files[file]!.properties[TtDatabaseProtocol.sessionProperty] = left.isEmpty ? nil : left
            changed()
        }
    }

    // MARK: - property tables

    private static func set(_ table: inout Properties, _ property: TtDatabaseProperty) {
        table[property.name] = property.values.map { Data($0) }
        if table[property.name]!.isEmpty { table[property.name] = nil }
    }

    /// `setProperties`: all but the type and the cache level are replaced.
    private static func replace(_ table: inout Properties, _ properties: [TtDatabaseProperty]) {
        table = table.filter { special.contains($0.key) }
        for property in properties { set(&table, property) }
    }

    private static func add(_ table: inout Properties, _ property: TtDatabaseProperty, unique: Bool) {
        var values = table[property.name] ?? []
        for value in property.values.map({ Data($0) }) where !unique || !values.contains(value) { values.append(value) }
        table[property.name] = values.isEmpty ? nil : values
    }

    /// No values deletes the property, else just the values given.
    private static func delete(_ table: inout Properties, _ property: TtDatabaseProperty) throws {
        guard let values = table[property.name] else { throw TtDatabaseResult.noSuchProperty }
        if property.values.isEmpty {
            table[property.name] = nil
            return
        }
        let doomed = Set(property.values.map { Data($0) })
        let left = values.filter { !doomed.contains($0) }
        guard left.count != values.count else { throw TtDatabaseResult.noSuchProperty }
        table[property.name] = left.isEmpty ? nil : left
    }
}
