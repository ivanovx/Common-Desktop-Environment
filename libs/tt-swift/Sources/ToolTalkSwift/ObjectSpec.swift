// Object specs (lib/api/c/api_spec.C, lib/db/tt_db_object.C): a type, a
// file and named properties, kept by the database server of the file's host.
// Changes stay here until `write`.

import Foundation
import ToolTalkCore

public final class ObjectSpec: @unchecked Sendable {
    private unowned let client: ToolTalkClient
    // Guarded by the client's lock.
    private var currentID: String
    private var isStored: Bool
    private var isModified = false
    private var properties: [TtDatabaseProperty] = []
    private var level: Int32 = -1
    private var storedType: String?
    private var file: String?
    private var access = TtDatabaseAccess(user: UInt32(getuid()), group: UInt32(getgid()), mode: .max)
    /// `.wrnStaleObjid` when the id asked for was that of a moved object.
    public private(set) var lookupStatus = TtStatus.ok

    public var id: String { client.locked { currentID } }
    /// The part of the id that moving the object does not change.
    public var key: String { TtObjectID.key(of: id) }

    fileprivate init(client: ToolTalkClient, id: String, file: String?) {
        self.client = client
        currentID = id
        self.file = file
        isStored = file == nil
    }

    private func db<T>(_ body: (TtDatabaseClient, String) throws -> T) throws -> T {
        let id = id
        guard let host = TtObjectID.host(of: id) else { throw TtDatabaseResult.noSuchObject }
        do { return try body(.on(host), id) } catch TtDatabaseResult.rpcConnectionFailed {
            return try body(.on(host), id)
        }
    }

    private func reporting<T>(_ body: () throws -> T) throws -> T {
        do { return try body() } catch let result as TtDatabaseResult { throw result.specStatus }
    }

    /// Follows forward pointers and reads the properties.
    fileprivate func load() throws {
        var visited: Set<String> = []
        while let target = try db({ try $0.resolve($1) }) {
            guard visited.insert(target).inserted else { throw TtDatabaseResult.corrupt }
            client.locked { currentID = target; lookupStatus = .wrnStaleObjid }
        }
        try refresh()
    }

    fileprivate func refresh() throws {
        guard client.locked({ isStored && !isModified }) else { return }
        let reply = try db { try $0.objectProperties($1) }
        client.locked { properties = reply.properties; level = reply.level }
    }

    // MARK: attributes

    public func networkFile() throws -> String {
        if let file = client.locked({ isStored ? nil : file }) { return file }
        return try reporting { try db { try $0.objectFile($1) } }
    }

    public func localFile() throws -> String { NetworkPath.local(try networkFile()) }

    public func type() throws -> String {
        if let known = client.locked({ storedType }) { return known }
        guard client.locked({ isStored }) else { return "" }
        let type = try reporting { try db { try $0.objectType($1) } }
        client.locked { storedType = type }
        return type
    }

    /// Only until the spec is first written.
    public func setType(_ otype: String) throws {
        try client.validateOtype(otype)
        try client.locked {
            guard !isStored else { throw TtStatus.errReadOnly }
            storedType = otype
        }
    }

    // MARK: properties

    public var propertyNames: [String] { client.locked { properties.map(\.name) } }

    public func values(of name: String) throws -> [[UInt8]] {
        try client.locked {
            guard let found = properties.first(where: { $0.name == name }) else { throw TtStatus.errPropName }
            return found.values
        }
    }

    public func addValue(_ value: [UInt8], to name: String) throws {
        guard !name.isEmpty else { throw TtStatus.errPropName }
        client.locked {
            if let known = properties.firstIndex(where: { $0.name == name }) {
                properties[known].values.append(value)
            } else {
                properties.append(TtDatabaseProperty(name, [value]))
            }
            isModified = true
        }
    }

    /// Replaces all values of the property; nil removes it.
    public func setValue(_ value: [UInt8]?, of name: String) throws {
        guard !name.isEmpty else { throw TtStatus.errPropName }
        client.locked {
            let known = properties.firstIndex { $0.name == name }
            switch (known, value) {
            case (let index?, let value?): properties[index].values = [value]
            case (let index?, nil): properties.remove(at: index)
            case (nil, let value?): properties.append(TtDatabaseProperty(name, [value]))
            case (nil, nil): break
            }
            isModified = true
        }
    }

    // MARK: storing

    /// Owner, group and mode are set through properties of these names.
    private func requestedAccess() -> TtDatabaseAccess? {
        var wanted = TtDatabaseAccess.open, found = false
        for (name, field) in [("_Owner", \TtDatabaseAccess.user), ("_Group", \.group), ("_Mode", \.mode)] {
            guard let property = properties.first(where: { $0.name == name }) else { continue }
            found = true
            if let value = property.values.first, let number = UInt32(String(decoding: value, as: UTF8.self)) {
                wanted[keyPath: field] = number
            }
        }
        return found ? wanted : nil
    }

    public func write() throws {
        let (stored, wanted) = client.locked { (isStored, requestedAccess()) }
        if let wanted {
            client.locked { access = wanted }
            if stored { try reporting { try db { try $0.setObjectAccess($1, wanted) } } }
        }
        if stored { try reporting { try update() } } else { try reporting { try create() } }
    }

    private func create() throws {
        let (type, file, properties, access) = client.locked { (storedType ?? "", file ?? "", self.properties, self.access) }
        guard !type.isEmpty else { throw TtDatabaseResult.noOtype }
        try db { try $0.createObject($1, file: file, otype: type, properties: properties, access: access) }
        client.locked { isStored = true; isModified = false }
        try refresh()
    }

    private func update() throws {
        let (properties, level) = client.locked { (self.properties, self.level) }
        let reply = try db { try $0.setObjectProperties($1, properties, level: level) }
        guard reply.result == .ok || reply.result == .updateConflict else { throw reply.result }
        client.locked {
            // On a conflict the stored properties win and are shown.
            self.properties = reply.properties
            self.level = reply.level
            isModified = false
        }
        if reply.result == .updateConflict { throw reply.result }
    }

    public func destroy() throws {
        guard client.locked({ isStored }) else { throw TtStatus.errObjid }
        try reporting { try db { try $0.removeObject($1) } }
        client.locked { client.specs[key] = nil }
    }

    /// Puts the object into another file and returns its new id. The old
    /// id stays good: it leads to the new one.
    public func move(to path: String) throws -> String {
        guard !path.isEmpty else { throw TtStatus.errPath }
        guard client.locked({ isStored }) else { throw TtStatus.errObjid }
        let target = NetworkPath.make(path)
        return try reporting {
            let old = id, source = try networkFile()
            guard source != target else { throw TtDatabaseResult.sameObject }
            let host = NetworkPath.host(of: target), destination = try TtDatabaseClient.on(host)
            let new = TtObjectID.make(key: key, host: host, partition: try destination.partition(of: target).partition)
            if new == old {
                try db { try $0.setObjectFile($1, target) }
                throw TtDatabaseResult.sameObjectID
            }
            let contents = try db { (try $0.objectProperties($1).properties, try $0.objectAccess($1)) }
            try destination.createObject(new, file: target, otype: try type(), properties: contents.0, access: contents.1)
            try db { try $0.removeObject($1, forwardTo: new) }
            client.locked { currentID = new }
            try refresh()
            return new
        }
    }

    /// A new object with the same contents.
    func copy(to path: String) throws -> String {
        let target = NetworkPath.make(path)
        guard try networkFile() != target else { throw TtDatabaseResult.sameObject }
        let new = try client.createSpec(inFile: target)
        let (properties, access) = try db { (try $0.objectProperties($1).properties, try $0.objectAccess($1)) }
        let type = try type()
        client.locked { new.properties = properties; new.access = access; new.storedType = type }
        try new.create()
        return new.id
    }
}

public extension ToolTalkClient {
    /// The spec with that id, read from the database if need be.
    func spec(_ id: String) throws -> ObjectSpec {
        _ = try process()
        let key = TtObjectID.key(of: id)
        if let known = locked({ specs[key] }) {
            do { try known.refresh() } catch let result as TtDatabaseResult {
                if result == .noSuchObject { locked { specs[key] = nil } }
                throw result.specStatus
            }
            return known
        }
        let new = ObjectSpec(client: self, id: id, file: nil)
        do { try new.load() } catch let result as TtDatabaseResult {
            throw result.specStatus.isError ? TtStatus.errObjid : result.specStatus
        }
        return locked {
            if let other = specs[key] { return other }
            specs[key] = new
            return new
        }
    }

    /// A spec for a thing in `file`. It is stored by its first `write`.
    func createSpec(inFile path: String) throws -> ObjectSpec {
        _ = try process()
        guard !path.isEmpty else { throw TtStatus.errPath }
        let file = NetworkPath.make(path), host = NetworkPath.host(of: file)
        let partition: String
        do { partition = try TtDatabaseClient.on(host).partition(of: file).partition }
        catch let result as TtDatabaseResult { throw result.specStatus }
        let spec = ObjectSpec(client: self, id: TtObjectID.make(key: Self.newObjectKey(), host: host, partition: partition),
                              file: file)
        locked { specs[spec.key] = spec }
        return spec
    }
}

private extension ToolTalkClient {
    static let keyLock = NSLock()
    nonisolated(unsafe) static var keyCounter: UInt64 = 0

    /// `_Tt_db_key`: version, host, time, process and counter.
    static func newObjectKey() -> String {
        let count = keyLock.withLock { () -> UInt64 in keyCounter += 1; return keyCounter }
        let host = UInt64(UInt32(truncatingIfNeeded: gethostid()))
        return "1|\(ttBase64(host))|\(ttBase64(UInt64(time(nil))))|\(ttBase64(UInt64(getpid()) << 16 | count & 0xffff))"
    }
}
