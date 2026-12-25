// Files (lib/mp/mp_c_file.C, lib/api/c/api_file.C, api_filemap.C).

import Foundation
import ToolTalkCore

/// A message as it waits in a file's database: its bare record in the
/// XDR version that every release understands.
enum QueuedMessage {
    static let version = TtProtocol.xdrVersion

    static func encode(_ message: TtMessage) -> [UInt8] {
        var w = XDRWriter(version: version)
        message.encode(to: &w, guards: message.fullGuards, updateMode: false)
        return w.bytes
    }

    static func decode(_ bytes: [UInt8], into message: TtMessage, session: TtSessionRef) throws {
        var r = XDRReader(bytes, version: version)
        try message.decode(from: &r, defaultSession: session)
    }
}

extension ToolTalkClient {
    /// Talks to the database server of the file's host. A connection that
    /// broke since its last use is made again once.
    func onDatabase<T>(of file: String, _ body: (TtDatabaseClient) throws -> T) throws -> T {
        let host = NetworkPath.host(of: file)
        do {
            do { return try body(TtDatabaseClient.on(host)) } catch TtDatabaseResult.rpcConnectionFailed {
                return try body(TtDatabaseClient.on(host))
            }
        } catch let result as TtDatabaseResult { throw result.fileStatus }
    }

    private func networkFile(_ path: String) throws -> String {
        guard !path.isEmpty else { throw TtStatus.errPath }
        return NetworkPath.make(path)
    }

    public func defaultFile() throws -> String? {
        let process = try process()
        return locked { process.defaultFile }.map { NetworkPath.local($0) }
    }

    public func setDefaultFile(_ path: String?) throws {
        let process = try process(), network = path.map { NetworkPath.make($0) }
        locked { process.defaultFile = network }
    }

    @discardableResult
    public func joinFile(_ path: String) throws -> TtStatus {
        let process = try process(), session = locked { process.session }
        let file = try networkFile(path)
        try onDatabase(of: file) { try $0.ensureFile(file) }
        let status = try session.status(.joinFile) { $0.procid(process); $0.ttString(file) }
        // wrnNotFound: no pattern of ours is about files, so nobody need know.
        if status != .wrnNotFound {
            locked { if !process.joinedFiles.contains(file) { process.joinedFiles.append(file) } }
            if status == .wrnStaleObjid { // first in this session to join it
                try onDatabase(of: file) { try $0.addSession(session.processTreeID, to: file) }
            } else if status != .ok { throw status }
            deliverQueued(on: file, process)
        }
        locked { process.defaultFile = file }
        return .ok
    }

    /// Sends the messages that waited for our ptypes to our session.
    private func deliverQueued(on file: String, _ process: ClientProcess) {
        let (ptypes, ref) = locked { (process.declaredPtypes, process.session.ref) }
        guard !ptypes.isEmpty, let waiting = try? onDatabase(of: file, { try $0.dequeue(for: ptypes, on: file) })
        else { return }
        for bytes in waiting {
            let message = TtClientMessage(client: self)
            guard (try? QueuedMessage.decode(bytes, into: message, session: ref)) != nil else { continue }
            message.state = .queued
            _ = try? dispatch(message, observersOnly: true)
        }
    }

    @discardableResult
    public func quitFile(_ path: String) throws -> TtStatus {
        let process = try process(), file = try networkFile(path)
        let status = try quitNetworkFile(file, process)
        locked { if process.defaultFile == file { process.defaultFile = nil } }
        return status
    }

    @discardableResult
    func quitNetworkFile(_ file: String, _ process: ClientProcess) throws -> TtStatus {
        let session = locked { process.session }
        defer { locked { process.joinedFiles.removeAll { $0 == file } } }
        let status = try session.status(.quitFile) { $0.procid(process); $0.ttString(file) }
        switch status {
        case .ok, .wrnNotFound: break
        case .wrnStaleObjid: // the last one in this session
            try onDatabase(of: file) { try $0.deleteSession(session.processTreeID, from: file) }
        default: throw status
        }
        return .ok
    }

    // MARK: - files with their objects

    /// What the original reports for moving, copying and destroying.
    private func fileOperation(_ body: () throws -> Void) throws {
        do { try body() } catch let result as TtDatabaseResult {
            switch result {
            case .connectionFailed, .openFailed: throw TtStatus.errDBExist
            case .rpcConnectionFailed: throw TtStatus.errDBAvail
            case .accessDenied: throw TtStatus.errAccess
            default: throw TtStatus.errInternal
            }
        }
    }

    private func database(_ file: String) throws -> TtDatabaseClient { try .on(NetworkPath.host(of: file)) }

    public func destroyFile(_ path: String) throws {
        _ = try process()
        let file = try networkFile(path)
        try fileOperation {
            let db = try database(file)
            try db.ensureFile(file)
            try db.removeFile(file)
        }
    }

    public func moveFile(_ path: String, to target: String) throws {
        try destroyFile(target)
        let old = try networkFile(path), new = try networkFile(target)
        guard old != new else { throw TtStatus.errInternal }
        try fileOperation {
            let db = try database(old)
            try db.ensureFile(old)
            if NetworkPath.host(of: old) == NetworkPath.host(of: new) { return try db.moveFile(old, to: new) }
            try copyContents(of: old, to: new) { _ = try self.spec($0).move(to: new) }
            try db.removeFile(old)
        }
    }

    public func copyFile(_ path: String, to target: String) throws {
        _ = try process()
        let old = try networkFile(path), new = try networkFile(target)
        guard old != new else { throw TtStatus.errInternal }
        try fileOperation {
            try database(old).ensureFile(old)
            try copyContents(of: old, to: new) { _ = try self.spec($0).copy(to: new) }
        }
    }

    private func copyContents(of old: String, to new: String, _ each: (String) throws -> Void) throws {
        let source = try database(old), destination = try database(new)
        let properties = try source.fileProperties(old), access = try source.fileAccess(old)
        let objects = try source.fileObjects(old)
        do { try destination.createFile(new, properties: properties, access: access) } catch TtDatabaseResult.fileExists {}
        for object in objects { try? each(object) }
    }

    /// The ids of the objects kept in the file.
    public func objects(inFile path: String) throws -> [String] {
        _ = try process()
        let file = try networkFile(path)
        try onDatabase(of: file) { try $0.ensureFile(file) }
        do { return try onDatabase(of: file) { try $0.fileObjects(file) } } catch { throw TtStatus.errInternal }
    }

    /// `_ttds_file_server`: the host whose database keeps the file.
    public func databaseHost(ofFile path: String) throws -> String {
        TtDatabaseClient.serverHost(for: NetworkPath.host(of: try networkFile(path)))
    }
}

/// File names that mean the same file on every host:
/// `TTN0HOST=0-4,RPATH=5-9,LPATH=10-14:hosts/real/shown`.
public enum NetworkFileName {
    private static let prefix = "TTN0"

    public static func make(_ path: String, host: String? = nil) throws -> String {
        if let host, !isThisHost(host) {
            let name = try onHost(host) { try $0.fileNameMap(path, toNetfile: true) }
            return name.hasPrefix(prefix) ? name : prefix + name
        }
        let shown = path.hasPrefix("/") ? path : FileManager.default.currentDirectoryPath + "/" + path
        let place = NetworkPath.locate(shown)
        var start = 0
        func range(_ text: String) -> String {
            defer { start += text.utf8.count }
            return "\(start)-\(start + text.utf8.count - 1)"
        }
        return prefix + "HOST=\(range(place.host)),RPATH=\(range(place.path)),LPATH=\(range(shown)):"
            + place.host + place.path + shown
    }

    public static func path(_ name: String, host: String? = nil) throws -> String {
        if let host, !isThisHost(host) {
            do { return try onHost(host) { try $0.fileNameMap(name, toNetfile: false) } } catch TtStatus.errPath {
                guard name.hasPrefix(prefix) else { throw TtStatus.errNetFile }
                // Servers of the first release know no prefix.
                do {
                    return try onHost(host) { try $0.fileNameMap(String(name.dropFirst(prefix.count)), toNetfile: false) }
                } catch TtStatus.errPath { throw TtStatus.errNetFile }
            }
        }
        guard let parts = parse(name) else { throw TtStatus.errNetFile }
        let here = NetworkPath.locate(parts.shown)
        if here.host == parts.host, here.path == parts.real { return parts.shown }
        return NetworkPath.local(parts.host + ":" + parts.real)
    }

    static func parse(_ name: String) -> (host: String, real: String, shown: String)? {
        let text = name.hasPrefix(prefix) ? name.dropFirst(prefix.count) : name[...]
        guard text.hasPrefix("HOST="), let colon = text.firstIndex(of: ":") else { return nil }
        let body = Array(text[text.index(after: colon)...].utf8)
        var fields: [Substring: String] = [:]
        for field in text[..<colon].split(separator: ",") {
            let pair = field.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { return nil }
            let ends = pair[1].split(separator: "-").compactMap { Int($0) }
            guard ends.count == 2, ends[0] >= 0, ends[1] >= ends[0], ends[1] < body.count else { return nil }
            fields[pair[0]] = String(decoding: body[ends[0]...ends[1]], as: UTF8.self)
        }
        guard let host = fields["HOST"], let real = fields["RPATH"], let shown = fields["LPATH"] else { return nil }
        return (host, real, shown)
    }

    private static func isThisHost(_ host: String) -> Bool {
        host == LocalHost.name || host == "localhost" || LocalHost.address(of: host) == LocalHost.address
    }

    private static func onHost<T>(_ host: String, _ body: (TtDatabaseClient) throws -> T) throws -> T {
        do { return try body(.on(host)) } catch let result as TtDatabaseResult {
            switch result {
            case .connectionFailed, .rpcConnectionFailed, .locked: throw TtStatus.errDBAvail
            case .unimplemented: throw TtStatus.errUnimp
            case .openFailed: throw TtStatus.errDBExist
            case .illegalFile: throw TtStatus.errPath
            default: throw TtStatus.errInternal
            }
        }
    }
}
