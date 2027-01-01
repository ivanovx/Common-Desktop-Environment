import Foundation

/// Кошчето на CDE (Trash.c): `$HOME/.dt/Trash` + информационен файл `.trashinfo`,
/// в който всеки ред е `<дълж. външно> <дълж. вътрешно> <външно име> <вътрешно име>`.
public final class TrashCan {
    public struct Item: Equatable, Sendable {
        /// Първоначален (пълен) път.
        public var external: String
        /// Име във вътрешността на кошчето.
        public var internalName: String
    }

    public enum TrashError: Error, CustomStringConvertible {
        case cannotInitialize(String)
        public var description: String {
            switch self {
            case .cannotInitialize(let p):
                return "The trash cannot be set up (\(p)). Check the permissions and the free space."
            }
        }
    }

    public let home: String
    public var directory: String { home + "/.dt/Trash" }
    public var infoFile: String { directory + "/.trashinfo" }
    private let fm = FileManager.default

    public init(home: String = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()) { self.home = home }

    public func ensureDirectory() throws {
        if !fm.fileExists(atPath: directory) {
            do { try fm.createDirectory(atPath: directory, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700]) }
            catch { throw TrashError.cannotInitialize(directory) }
        }
    }

    // MARK: .trashinfo

    /// Реализира формата от `WriteEntry`; дължините са в байтове (strlen).
    static func encode(_ items: [Item]) -> String {
        items.map { "\($0.external.utf8.count) \($0.internalName.utf8.count) \($0.external) \($0.internalName)\n" }
            .joined()
    }

    /// Като в C кода: ред с несъответстващи дължини се пропуска, а записи, чийто вътрешен файл
    /// вече не съществува, се игнорират.
    static func decode(_ text: String, exists: (String) -> Bool) -> [Item] {
        var items: [Item] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let bytes = Array(line.utf8)
            // две числа в началото
            var idx = 0
            func number() -> Int? {
                let s = idx
                while idx < bytes.count, bytes[idx] >= 48, bytes[idx] <= 57 { idx += 1 }
                guard idx > s else { return nil }
                return Int(String(decoding: bytes[s..<idx], as: UTF8.self))
            }
            guard let ext = number(), idx < bytes.count, bytes[idx] == 32 else { continue }
            idx += 1
            guard let int = number(), idx < bytes.count, bytes[idx] == 32 else { continue }
            idx += 1
            guard bytes.count >= idx + ext + 1 + int, bytes[idx + ext] == 32 else { continue }
            let external = String(decoding: bytes[idx..<idx + ext], as: UTF8.self)
            let internalName = String(decoding: bytes[idx + ext + 1..<idx + ext + 1 + int], as: UTF8.self)
            if exists(internalName) { items.append(Item(external: external, internalName: internalName)) }
        }
        return items
    }

    public func items() throws -> [Item] {
        try ensureDirectory()
        guard let data = fm.contents(atPath: infoFile) else { return [] }
        let dir = directory
        return Self.decode(String(decoding: data, as: UTF8.self)) {
            var st = stat()
            return lstat(dir + "/" + $0, &st) == 0
        }
    }

    /// Без да създава кошчето – ползва се за иконата на десктопа.
    public var isEmpty: Bool {
        guard let names = try? fm.contentsOfDirectory(atPath: directory) else { return true }
        return !names.contains { $0 != ".trashinfo" && $0 != ".trashinfo.new" }
    }

    private func write(_ items: [Item]) throws {
        try ensureDirectory()
        let tmp = infoFile + ".new"
        try Self.encode(items).write(toFile: tmp, atomically: false, encoding: .utf8)
        _ = chmod(tmp, 0o666)
        if fm.fileExists(atPath: infoFile) { try fm.removeItem(atPath: infoFile) }
        try fm.moveItem(atPath: tmp, toPath: infoFile)
    }

    // MARK: Операции

    /// `CreateTrashFilename`: `име`, при заетост `име_1.ext`, `име_2.ext`, ...
    public func uniqueName(for baseName: String) -> String {
        func taken(_ n: String) -> Bool { var st = stat(); return lstat(directory + "/" + n, &st) == 0 }
        if !taken(baseName) { return baseName }
        var stem = baseName, ext: String?
        if let dot = baseName.lastIndex(of: ".") {
            stem = String(baseName[..<dot])
            ext = String(baseName[baseName.index(after: dot)...])
        }
        var i = 1
        while true {
            let n = ext.map { "\(stem)_\(i).\($0)" } ?? "\(stem)_\(i)"
            if !taken(n) { return n }
            i += 1
        }
    }

    /// Премества файлове в кошчето. Файл, който вече е в кошчето, се отхвърля (като в C кода).
    @discardableResult
    public func trash(_ paths: [String]) throws -> [Item] {
        try ensureDirectory()
        var all = try items()
        var added: [Item] = []
        for p in paths {
            let full = (p as NSString).standardizingPath
            if full == directory || full.hasPrefix(directory + "/") { continue }
            let name = uniqueName(for: (full as NSString).lastPathComponent)
            do { try fm.moveItem(atPath: full, toPath: directory + "/" + name) } catch {
                try? write(all) // the files moved so far can still be restored
                throw error
            }
            let item = Item(external: full, internalName: name)
            all.append(item)
            added.append(item)
        }
        try write(all)
        return added
    }

    /// Връща елемент на първоначалното му място (папката се създава при нужда).
    public func restore(_ item: Item) throws {
        var all = try items()
        let dest = item.external
        try fm.createDirectory(atPath: (dest as NSString).deletingLastPathComponent,
                               withIntermediateDirectories: true)
        var target = dest
        if fm.fileExists(atPath: dest) { target = SyncEngine.generateNewPath(dest) }
        try fm.moveItem(atPath: directory + "/" + item.internalName, toPath: target)
        all.removeAll { $0 == item }
        try write(all)
    }

    public func empty() throws {
        try ensureDirectory()
        for n in try fm.contentsOfDirectory(atPath: directory) where n != ".trashinfo" {
            try fm.removeItem(atPath: directory + "/" + n)
        }
        try write([])
    }
}
