import Foundation
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// Writer/reader for the ICE authority file format used by legacy ToolTalk.
/// The file remains compatible with libICE's counted 16-bit big-endian fields.
public final class ToolTalkICEAuthStore {
    private struct Entry {
        var protocolName: Data
        var protocolData: Data
        var networkID: Data
        var authName: Data
        var authData: Data
    }

    public let path: String
    public let networkID: String
    public let cookie: Data
    private let lockPath: String
    private let createPath: String
    private var lockDescriptor: Int32 = -1
    private var active = true

    public init(program: UInt32, authLevel: UInt32, host: String, rpcVersion: UInt32,
                path: String? = nil) throws {
        guard let authorityPath = path ?? ProcessInfo.processInfo.environment["TTAUTHORITY"]
                ?? ProcessInfo.processInfo.environment["HOME"].map({ "\($0)/.TTauthority" }) else {
            throw ToolTalkError.protocolError("TTAUTHORITY or HOME is not set")
        }
        self.path = authorityPath
        networkID = "\(program)/\(authLevel)/\(host)/\(rpcVersion)"
        lockPath = authorityPath + "-l"
        createPath = authorityPath + "-c"
        var generator = SystemRandomNumberGenerator()
        cookie = Data((0..<16).map { _ in UInt8.random(in: 1...255, using: &generator) })
        try acquireLegacyLock()
        do { try insertCookie(); releaseLock() }
        catch { releaseLock(); throw error }
    }

    deinit { revoke() }

    public func revoke() {
        guard active else { return }
        do {
            try acquireLegacyLock()
            var entries = try readEntries()
            entries.removeAll {
                $0.protocolName == Data("TT".utf8) && $0.protocolData.isEmpty
                    && $0.networkID == Data(networkID.utf8)
                    && $0.authName == Data("MIT-MAGIC-COOKIE-1".utf8)
            }
            try writeEntries(entries)
            releaseLock()
            active = false
        } catch {
            releaseLock()
            FileHandle.standardError.write(Data("ttsession-swift: could not revoke ICEAUTH entry: \(error.localizedDescription)\n".utf8))
        }
    }

    private func acquireLegacyLock() throws {
        let parent = URL(fileURLWithPath: path).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        for _ in 0..<10 {
            let fd = open(createPath, O_WRONLY | O_CREAT | O_EXCL, mode_t(0o600))
            if fd >= 0 {
                _ = close(fd)
                if link(createPath, lockPath) == 0 {
                    lockDescriptor = open(lockPath, O_RDONLY)
                    if lockDescriptor < 0 { throw ToolTalkError.connectionFailed("could not open ToolTalk authority lock") }
                    return
                }
                _ = unlink(createPath)
                if errno != EEXIST { throw ToolTalkError.connectionFailed(String(cString: strerror(errno))) }
            } else if errno != EEXIST {
                throw ToolTalkError.connectionFailed("could not create ToolTalk authority lock: \(String(cString: strerror(errno)))")
            } else if let attributes = try? FileManager.default.attributesOfItem(atPath: createPath),
                      let modified = attributes[.modificationDate] as? Date,
                      Date().timeIntervalSince(modified) > 600 {
                // Matches libICE's ten-minute dead-lock policy.
                _ = unlink(lockPath); _ = unlink(createPath)
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        throw ToolTalkError.connectionFailed("timed out acquiring ToolTalk authority lock")
    }

    private func releaseLock() {
        if lockDescriptor >= 0 { _ = close(lockDescriptor); lockDescriptor = -1 }
        _ = unlink(lockPath); _ = unlink(createPath)
    }

    private func insertCookie() throws {
        var entries = try readEntries()
        entries.removeAll {
            $0.protocolName == Data("TT".utf8) && $0.protocolData.isEmpty
                && $0.networkID == Data(networkID.utf8)
                && $0.authName == Data("MIT-MAGIC-COOKIE-1".utf8)
        }
        entries.append(Entry(protocolName: Data("TT".utf8), protocolData: Data(),
                             networkID: Data(networkID.utf8),
                             authName: Data("MIT-MAGIC-COOKIE-1".utf8), authData: cookie))
        try writeEntries(entries)
    }

    private func readEntries() throws -> [Entry] {
        guard FileManager.default.fileExists(atPath: path) else { return [] }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        var cursor = 0
        var result: [Entry] = []
        while cursor < data.count {
            let protocolName = try readString(data, &cursor)
            let protocolData = try readCounted(data, &cursor)
            let networkID = try readString(data, &cursor)
            let authName = try readString(data, &cursor)
            let authData = try readCounted(data, &cursor)
            result.append(Entry(protocolName: protocolName, protocolData: protocolData,
                                networkID: networkID, authName: authName, authData: authData))
            guard result.count <= 100_000 else { throw ToolTalkError.protocolError("authority file has too many entries") }
        }
        return result
    }

    private func writeEntries(_ entries: [Entry]) throws {
        var data = Data()
        for entry in entries {
            try appendString(entry.protocolName, to: &data)
            try appendCounted(entry.protocolData, to: &data)
            try appendString(entry.networkID, to: &data)
            try appendString(entry.authName, to: &data)
            try appendCounted(entry.authData, to: &data)
        }
        let temp = path + "-n"
        _ = unlink(temp)
        guard FileManager.default.createFile(atPath: temp, contents: data,
                                             attributes: [.posixPermissions: 0o600]) else {
            throw ToolTalkError.connectionFailed("could not write ToolTalk authority temp file")
        }
        let fd = open(temp, O_RDONLY)
        if fd >= 0 { _ = fsync(fd); _ = close(fd) }
        guard rename(temp, path) == 0 else {
            _ = unlink(temp)
            throw ToolTalkError.connectionFailed("could not install ToolTalk authority file: \(String(cString: strerror(errno)))")
        }
        _ = chmod(path, mode_t(0o600))
    }

    private func readString(_ data: Data, _ cursor: inout Int) throws -> Data {
        let bytes = try readField(data, &cursor)
        return bytes
    }

    private func readCounted(_ data: Data, _ cursor: inout Int) throws -> Data {
        try readField(data, &cursor)
    }

    private func readField(_ data: Data, _ cursor: inout Int) throws -> Data {
        guard cursor + 2 <= data.count else { throw ToolTalkError.protocolError("truncated ToolTalk authority file") }
        let length = Int(data[cursor]) << 8 | Int(data[cursor + 1]); cursor += 2
        guard length <= data.count - cursor else { throw ToolTalkError.protocolError("invalid ToolTalk authority field length") }
        let value = Data(data[cursor..<(cursor + length)]); cursor += length
        return value
    }

    private func appendString(_ value: Data, to data: inout Data) throws { try appendField(value, to: &data) }
    private func appendCounted(_ value: Data, to data: inout Data) throws { try appendField(value, to: &data) }

    private func appendField(_ value: Data, to data: inout Data) throws {
        guard value.count <= Int(UInt16.max) else { throw ToolTalkError.protocolError("ToolTalk authority field exceeds 65535 bytes") }
        data.append(UInt8(value.count >> 8)); data.append(UInt8(value.count & 0xff)); data.append(value)
    }
}
