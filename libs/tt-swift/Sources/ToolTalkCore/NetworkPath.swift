// Network path names, `host:/path` (lib/db/tt_db_network_path.C,
// lib/util/tt_path.C, tt_file_system.C). A file on an NFS mount is named by
// the server that exports it, every other file by this host.

import Foundation

public enum NetworkPath {
    public static func isNetwork(_ path: String) -> Bool {
        guard let colon = path.firstIndex(of: ":") else { return false }
        return !path[..<colon].contains("/") && path[path.index(after: colon)...].first == "/"
    }

    public static func host(of path: String) -> String {
        isNetwork(path) ? String(path.prefix { $0 != ":" }) : LocalHost.name
    }

    /// `_tt_realpath`: resolves as much of the path as exists.
    public static func real(_ path: String) -> String {
        guard !path.isEmpty else { return path }
        var left = path.hasPrefix("/") ? path : FileManager.default.currentDirectoryPath + "/" + path
        var missing: [Substring] = []
        while true {
            if let resolved = realpath(left, nil) {
                defer { free(resolved) }
                let base = String(cString: resolved)
                if missing.isEmpty { return base }
                return (base == "/" ? "" : base) + "/" + missing.reversed().joined(separator: "/")
            }
            let parts = left.split(separator: "/")
            guard let last = parts.last else { return path }
            missing.append(last)
            left = "/" + parts.dropLast().joined(separator: "/")
        }
    }

    public struct Location: Sendable {
        public var host: String
        /// Path on `host`.
        public var path: String
        /// Where the file system is mounted here.
        public var mountPoint: String
        public var isLocal: Bool
        public var network: String { host + ":" + path }
    }

    /// Finds the file system of a local path.
    public static func locate(_ path: String) -> Location {
        let local = real(path)
        var best = Location(host: LocalHost.name, path: local, mountPoint: "/", isLocal: true)
        for mount in mounts() {
            let prefix = mount.point == "/" ? "/" : mount.point + "/"
            guard local == mount.point || local.hasPrefix(prefix),
                  mount.point.utf8.count >= best.mountPoint.utf8.count else { continue }
            best.mountPoint = mount.point
            if mount.type.hasPrefix("nfs"), let colon = mount.source.range(of: ":/") {
                let export = String(mount.source[mount.source.index(after: colon.lowerBound)...])
                let rest = local.dropFirst(mount.point == "/" ? 0 : mount.point.count)
                best.host = String(mount.source[..<colon.lowerBound])
                best.path = (export == "/" ? "" : export) + rest
                if best.path.isEmpty { best.path = "/" }
                best.isLocal = false
            } else {
                best.host = LocalHost.name
                best.path = local
                best.isLocal = true
            }
        }
        return best
    }

    public static func make(_ path: String) -> String {
        path.isEmpty || isNetwork(path) ? path : locate(path).network
    }

    /// `_tt_network_path_to_local_path`.
    public static func local(_ path: String) -> String {
        guard isNetwork(path) else { return path }
        let host = host(of: path), remote = ttLocalPath(fromNetwork: path)
        guard host != LocalHost.name else { return remote }
        for mount in mounts() where mount.type.hasPrefix("nfs") && mount.source.hasPrefix(host + ":/") {
            let export = String(mount.source.dropFirst(host.count + 1))
            if remote == export || remote.hasPrefix(export == "/" ? "/" : export + "/") {
                return (mount.point == "/" ? "" : mount.point) + remote.dropFirst(export == "/" ? 0 : export.count)
            }
        }
        return remote
    }

    private struct Mount { var source, point, type: String }

    private static func mounts() -> [Mount] {
        guard let data = FileManager.default.contents(atPath: "/proc/self/mounts") else { return [] }
        return String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { line in
            let fields = line.split(separator: " ").map { unescape($0) }
            return fields.count >= 3 ? Mount(source: fields[0], point: fields[1], type: fields[2]) : nil
        }
    }

    /// The kernel writes blanks and backslashes as `\040`.
    private static func unescape(_ text: Substring) -> String {
        guard text.contains("\\") else { return String(text) }
        var out: [UInt8] = [], bytes = Array(text.utf8)[...]
        while let byte = bytes.popFirst() {
            if byte == 0x5c, let code = UInt8(String(decoding: bytes.prefix(3), as: UTF8.self), radix: 8) {
                out.append(code)
                bytes = bytes.dropFirst(3)
            } else {
                out.append(byte)
            }
        }
        return String(decoding: out, as: UTF8.self)
    }
}
