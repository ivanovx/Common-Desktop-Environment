// Client of the ToolTalk database server (lib/db/tt_db_client.C,
// tt_db_file.C). One connection per host, shared by all threads.

import Foundation
import ToolTalkCore

public final class TtDatabaseClient: @unchecked Sendable {
    public let host: String
    private let rpc: RPCConnection
    public static let me = TtDatabaseAccess(user: UInt32(getuid()), group: UInt32(getgid()), mode: .max)

    private init(host: String) throws {
        self.host = host
        do {
            rpc = try RPCConnection.connect(host: host, program: TtDatabaseProtocol.program,
                                            version: TtDatabaseProtocol.version)
        } catch { throw TtDatabaseResult.openFailed }
        rpc.useUnixCredential()
    }

    // MARK: - connections by host

    private static let lock = NSLock()
    nonisolated(unsafe) private static var clients: [String: TtDatabaseClient] = [:]

    /// `_Tt_db_hostname_redirection_map`: `$TT_HOSTNAME_MAP` lets a
    /// site serve several hosts' databases from one machine.
    private static let redirections: [String: String] = {
        let env = ProcessInfo.processInfo.environment
        let path = env["TT_HOSTNAME_MAP"] ?? env["_SUN_TT_HOSTNAME_MAP"] ?? (env["HOME"] ?? "") + "/.tt/hostname_map"
        let text = FileManager.default.contents(atPath: path)
            ?? FileManager.default.contents(atPath: "/etc/tt/hostname_map") ?? Data()
        var map: [String: String] = [:]
        for line in String(decoding: text, as: UTF8.self).split(separator: "\n") where !line.hasPrefix("#") {
            let words = line.split { $0 == " " || $0 == "\t" }
            if words.count >= 2 { map[String(words[0])] = String(words[1]) }
        }
        return map
    }()

    public static func serverHost(for host: String) -> String { redirections[host] ?? host }

    public static func on(_ host: String) throws -> TtDatabaseClient {
        let host = serverHost(for: host)
        lock.lock()
        let known = clients[host]
        lock.unlock()
        if let known { return known }
        let client = try TtDatabaseClient(host: host) // may take long: not under the lock
        lock.lock()
        defer { lock.unlock() }
        if let other = clients[host] { return other }
        clients[host] = client
        return client
    }

    public static func disconnectAll() {
        lock.lock()
        clients.removeAll()
        lock.unlock()
    }

    private func forget() {
        Self.lock.lock()
        if Self.clients[host] === self { Self.clients[host] = nil }
        Self.lock.unlock()
    }

    // MARK: - calls

    private func call(_ procedure: TtDatabaseProcedure, _ body: (inout XDRWriter) -> Void = { _ in }) throws -> XDRReader {
        var w = XDRWriter()
        body(&w)
        do {
            return XDRReader(try rpc.call(procedure.rawValue, w.bytes))
        } catch let status as TtStatus {
            throw status == .errUnimp ? TtDatabaseResult.unimplemented : .rpcFailed
        } catch {
            forget() // the next use connects again
            throw TtDatabaseResult.rpcConnectionFailed
        }
    }

    private func check(_ r: inout XDRReader) throws {
        let result: TtDatabaseResult = try r.enum()
        guard result == .ok else { throw result }
    }

    private func simple(_ procedure: TtDatabaseProcedure, _ body: (inout XDRWriter) -> Void) throws {
        var r = try call(procedure, body)
        try check(&r)
    }

    /// Calls answering a cache level and a result.
    @discardableResult
    private func leveled(_ procedure: TtDatabaseProcedure, _ body: (inout XDRWriter) -> Void) throws -> Int32 {
        var r = try call(procedure, body)
        let level = try r.int()
        try check(&r)
        return level
    }

    public func partition(of networkPath: String) throws -> (partition: String, networkPath: String) {
        var r = try call(.filePartition) { $0.cString(networkPath) }
        let found = (try r.cString(), try r.cString())
        try check(&r)
        return found
    }

    public func createFile(_ file: String, properties: [TtDatabaseProperty] = [], access: TtDatabaseAccess = me) throws {
        try leveled(.createFile) { $0.cString(file); $0.properties(properties); access.encode(to: &$0) }
    }

    /// `_Tt_db_file`: the file's entry is made on first use.
    public func ensureFile(_ file: String) throws {
        var r = try call(.isFileInDatabase) { $0.cString(file); Self.me.encode(to: &$0) }
        _ = try r.bool()
        do { try check(&r) } catch TtDatabaseResult.noSuchFile {
            do { try createFile(file) } catch TtDatabaseResult.fileExists {}
        }
    }

    public func removeFile(_ file: String) throws {
        try simple(.removeFile) { $0.cString(file); Self.me.encode(to: &$0) }
    }

    public func moveFile(_ file: String, to target: String) throws {
        try simple(.moveFile) { $0.cString(file); $0.cString(target); Self.me.encode(to: &$0) }
    }

    public func setFileProperties(_ file: String, _ properties: [TtDatabaseProperty]) throws {
        try leveled(.setFileProperties) { $0.cString(file); $0.properties(properties); Self.me.encode(to: &$0) }
    }

    public func addFileProperty(_ file: String, _ property: TtDatabaseProperty, unique: Bool) throws {
        try leveled(.addFileProperty) {
            $0.cString(file); property.encode(to: &$0); $0.bool(unique); Self.me.encode(to: &$0)
        }
    }

    public func deleteFileProperty(_ file: String, _ property: TtDatabaseProperty) throws {
        try leveled(.deleteFileProperty) { $0.cString(file); property.encode(to: &$0); Self.me.encode(to: &$0) }
    }

    public func fileProperty(_ file: String, _ name: String) throws -> TtDatabaseProperty {
        var r = try call(.fileProperty) { $0.cString(file); $0.cString(name); Self.me.encode(to: &$0); $0.int(-1) }
        let property = try TtDatabaseProperty.decode(from: &r)
        _ = try r.int()
        try check(&r)
        return property
    }

    public func fileProperties(_ file: String) throws -> [TtDatabaseProperty] {
        var r = try call(.fileProperties) { $0.cString(file); Self.me.encode(to: &$0); $0.int(-1) }
        let properties = try r.properties()
        _ = try r.int()
        try check(&r)
        return properties
    }

    public func fileObjects(_ file: String) throws -> [String] {
        var r = try call(.fileObjects) { $0.cString(file); Self.me.encode(to: &$0); $0.int(-1) }
        let objects = try r.list { try $0.cString() }
        _ = try r.int()
        try check(&r)
        return objects
    }

    public func fileAccess(_ file: String) throws -> TtDatabaseAccess {
        var r = try call(.fileAccess) { $0.cString(file); Self.me.encode(to: &$0) }
        let access = try TtDatabaseAccess.decode(from: &r)
        try check(&r)
        return access
    }

    // MARK: sessions interested in a file, and messages waiting on it

    public func sessions(of file: String) throws -> [String] {
        do {
            return try fileProperty(file, TtDatabaseProtocol.sessionProperty).values
                .map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        } catch TtDatabaseResult.noSuchProperty { return [] }
    }

    public func addSession(_ session: String, to file: String) throws {
        try addFileProperty(file, .init(TtDatabaseProtocol.sessionProperty, text: session), unique: true)
    }

    public func deleteSession(_ session: String, from file: String) throws {
        do {
            try deleteFileProperty(file, .init(TtDatabaseProtocol.sessionProperty, text: session))
        } catch TtDatabaseResult.noSuchProperty {}
    }

    // MARK: server-wide session records (tt_type_comp -G, ttdbck)

    /// TT_GET_ALL_SESSIONS, following the server's paging cursor.
    public func allSessions() throws -> [String] {
        var cursor: [Int32] = [], all: [String] = []
        repeat {
            let sent = cursor
            var r = try call(.allSessions) { w in w.list(sent) { $0.int($1) } }
            cursor = try r.list { try $0.int() }
            all += try r.list { try $0.cString() }
        } while !cursor.isEmpty
        return all
    }

    /// TT_GARBAGE_COLLECT: the server drops records of dead sessions.
    public func garbageCollect() throws {
        _ = try call(.garbageCollect)
    }

    /// TT_DELETE_SESSION: forget one session everywhere on the server.
    public func deleteSessionRecord(_ session: String) throws {
        _ = try call(.deleteSession) { $0.cString(session) }
    }

    public func queue(_ message: [UInt8], for ptypes: [String], on file: String) throws {
        try simple(.queueMessage) { w in
            w.cString(file)
            w.list(ptypes) { $0.cString($1) }
            w.opaque(message)
        }
    }

    public func dequeue(for ptypes: [String], on file: String) throws -> [[UInt8]] {
        var r = try call(.dequeueMessages) { w in w.cString(file); w.list(ptypes) { $0.cString($1) } }
        let messages = try r.list { try $0.opaque() }
        try check(&r)
        return messages
    }

    // MARK: objects

    public func createObject(_ objid: String, file: String, otype: String, properties: [TtDatabaseProperty],
                             access: TtDatabaseAccess) throws {
        try leveled(.createObject) {
            $0.cString(file); $0.cString(objid); $0.cString(otype)
            $0.properties(properties); access.encode(to: &$0)
        }
    }

    public func removeObject(_ objid: String, forwardTo target: String? = nil) throws {
        try simple(.removeObject) { $0.cString(objid); $0.cString(target); Self.me.encode(to: &$0) }
    }

    /// Where the object went, or nil when `objid` is current.
    public func resolve(_ objid: String) throws -> String? {
        var r = try call(.isObjectInDatabase) { $0.cString(objid); Self.me.encode(to: &$0) }
        let target = try r.cString()
        do { try check(&r) } catch TtDatabaseResult.forwardPointer { return target }
        return nil
    }

    public struct ObjectProperties: Sendable {
        public var properties: [TtDatabaseProperty]
        public var level: Int32
        public var result: TtDatabaseResult
    }

    private func objectReply(_ r: XDRReader) throws -> ObjectProperties {
        var r = r
        let properties = try r.properties()
        _ = try r.cString()
        return ObjectProperties(properties: properties, level: try r.int(), result: try r.enum())
    }

    /// An update conflict answers the properties now in the database.
    public func setObjectProperties(_ objid: String, _ properties: [TtDatabaseProperty], level: Int32) throws -> ObjectProperties {
        try objectReply(call(.setObjectProperties) {
            $0.cString(objid); $0.properties(properties); Self.me.encode(to: &$0); $0.int(level)
        })
    }

    public func objectProperties(_ objid: String) throws -> ObjectProperties {
        let reply = try objectReply(call(.objectProperties) { $0.cString(objid); Self.me.encode(to: &$0); $0.int(-1) })
        guard reply.result == .ok else { throw reply.result }
        return reply
    }

    private func text(_ procedure: TtDatabaseProcedure, _ objid: String) throws -> String {
        var r = try call(procedure) { $0.cString(objid); Self.me.encode(to: &$0) }
        let value = try r.cString()
        try check(&r)
        return value
    }

    public func objectType(_ objid: String) throws -> String { try text(.objectType, objid) }
    public func objectFile(_ objid: String) throws -> String { try text(.objectFile, objid) }

    public func setObjectFile(_ objid: String, _ file: String) throws {
        try simple(.setObjectFile) { $0.cString(objid); $0.cString(file); Self.me.encode(to: &$0) }
    }

    public func objectAccess(_ objid: String) throws -> TtDatabaseAccess {
        var r = try call(.objectAccess) { $0.cString(objid); Self.me.encode(to: &$0) }
        let access = try TtDatabaseAccess.decode(from: &r)
        try check(&r)
        return access
    }

    public func setObjectAccess(_ objid: String, _ access: TtDatabaseAccess) throws {
        try simple(.setObjectAccess) { $0.cString(objid); access.encode(to: &$0); Self.me.encode(to: &$0) }
    }

    // MARK: portable file names

    public func fileNameMap(_ name: String, toNetfile: Bool) throws -> String {
        var r = try call(toNetfile ? .fileToNetfile : .netfileToFile) { $0.cString(name) }
        let result = try r.cString()
        try check(&r)
        return result
    }
}
