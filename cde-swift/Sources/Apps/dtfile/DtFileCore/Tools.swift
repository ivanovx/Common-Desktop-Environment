import Foundation

// MARK: - Търсене (Find.c)

public enum FindEngine {
    public struct Query: Sendable {
        public var root: String
        public var namePattern = "*"
        public var contains: String?
        public var caseInsensitive = false
        public var followLinks = false
        public var limit = 10_000
        public init(root: String) { self.root = root }
    }

    public static func find(_ q: Query) -> [String] {
        let fm = FileManager.default
        guard let en = fm.enumerator(atPath: q.root) else { return [] }
        var out: [String] = []
        for case let rel as String in en {
            let name = (rel as NSString).lastPathComponent
            guard fnmatch(q.namePattern, name, 0) == 0 else { continue }
            let full = (q.root as NSString).appendingPathComponent(rel)
            var st = stat()
            guard lstat(full, &st) == 0 else { continue }
            let isLink = (st.st_mode & S_IFMT) == S_IFLNK
            if isLink && !q.followLinks { if q.contains != nil { continue } }
            if let needle = q.contains, !needle.isEmpty {
                guard (st.st_mode & S_IFMT) == S_IFREG, st.st_size < 20_000_000,
                      let data = fm.contents(atPath: full) else { continue }
                let text = String(decoding: data, as: UTF8.self)
                let hit = q.caseInsensitive ? text.range(of: needle, options: .caseInsensitive) != nil
                                            : text.contains(needle)
                if !hit { continue }
            }
            out.append(full)
            if out.count >= q.limit { break }
        }
        return out.sorted()
    }
}

// MARK: - Права (ModAttr.c)

public struct Permissions: Equatable, Sendable {
    public var ownerRead = false, ownerWrite = false, ownerExecute = false
    public var groupRead = false, groupWrite = false, groupExecute = false
    public var otherRead = false, otherWrite = false, otherExecute = false
    public var setUID = false, setGID = false, sticky = false

    public init() {}
    public init(mode: UInt16) {
        let m = Int(mode)
        ownerRead = m & 0o400 != 0; ownerWrite = m & 0o200 != 0; ownerExecute = m & 0o100 != 0
        groupRead = m & 0o040 != 0; groupWrite = m & 0o020 != 0; groupExecute = m & 0o010 != 0
        otherRead = m & 0o004 != 0; otherWrite = m & 0o002 != 0; otherExecute = m & 0o001 != 0
        setUID = m & 0o4000 != 0; setGID = m & 0o2000 != 0; sticky = m & 0o1000 != 0
    }

    public var mode: UInt16 {
        var m = 0
        if ownerRead { m |= 0o400 }; if ownerWrite { m |= 0o200 }; if ownerExecute { m |= 0o100 }
        if groupRead { m |= 0o040 }; if groupWrite { m |= 0o020 }; if groupExecute { m |= 0o010 }
        if otherRead { m |= 0o004 }; if otherWrite { m |= 0o002 }; if otherExecute { m |= 0o001 }
        if setUID { m |= 0o4000 }; if setGID { m |= 0o2000 }; if sticky { m |= 0o1000 }
        return UInt16(m)
    }
}

// MARK: - Файлови операции (FileManip.c, MkDir.c)

public enum FileOps {
    public struct OpError: Error, CustomStringConvertible {
        public var description: String
    }

    public static func setPermissions(_ p: Permissions, at path: String) throws {
        guard chmod(path, mode_t(p.mode)) == 0 else {
            throw OpError(description: "\(path): \(String(cString: strerror(errno)))")
        }
    }

    public static func makeDirectory(_ path: String) throws {
        guard mkdir(path, 0o755) == 0 else {
            throw OpError(description: "\(path): \(String(cString: strerror(errno)))")
        }
    }

    /// Създава празен файл; съществуващ файл никога не се пипа (O_EXCL).
    public static func makeFile(_ path: String) throws {
        let descriptor = open(path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else {
            throw OpError(description: "\(path): \(String(cString: strerror(errno)))")
        }
        close(descriptor)
    }

    /// `directory/name`, а при заето име – `name_1`, `name_2`, ...
    public static func freePath(in directory: String, name: String) -> String {
        let path = (directory as NSString).appendingPathComponent(name)
        var st = stat()
        return lstat(path, &st) == 0 ? SyncEngine.generateNewPath(path) : path
    }

    /// Преименуване в същата папка; отказва, ако името съдържа '/' или целта съществува.
    @discardableResult
    public static func rename(_ path: String, to newName: String) throws -> String {
        guard !newName.isEmpty, !newName.contains("/") else { throw OpError(description: "невалидно име: \(newName)") }
        let dest = ((path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(newName)
        var st = stat()
        if lstat(dest, &st) == 0 { throw OpError(description: "\(dest) вече съществува") }
        guard Foundation.rename(path, dest) == 0 else {
            throw OpError(description: "\(path): \(String(cString: strerror(errno)))")
        }
        return dest
    }
}
