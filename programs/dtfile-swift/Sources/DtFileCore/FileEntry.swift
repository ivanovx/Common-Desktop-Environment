import Foundation

/// Логически тип на файл (Main.h: LT_DIRECTORY, LT_DATA, LT_BROKEN_LINK, ...).
public enum LogicalType: String, Sendable, CaseIterable {
    case folder = "FOLDER"
    case data = "DATA"
    case executable = "EXECUTABLE"
    case brokenLink = "BROKEN_LINK"
    case recursiveLink = "RECURSIVE_LINK"
    case nonWritableFolder = "NON_WRITABLE_FOLDER"
    case trash = "TRASH_FOLDER"
    /// "." и ".." имат собствени типове, за да могат да се филтрират (Filter.h).
    case currentFolder = "CURRENT_FOLDER"
    case dotFolder = "DOT_FOLDER"
    /// Скрит файл/папка (име, започващо с точка).
    case dotFile = "DOT_FILE"
}

public struct FileEntry: Equatable, Sendable {
    public var name: String
    public var path: String
    public var type: LogicalType
    public var isDirectory: Bool
    public var isSymlink: Bool
    public var linkTarget: String?
    public var size: UInt64
    public var modified: Date
    public var mode: UInt16          // st_mode & 07777
    public var owner: String
    public var group: String

    public var isDotEntry: Bool { name.hasPrefix(".") }
}

public enum FileClassifier {
    /// Прочита записа за `path` (lstat + stat за връзки) и определя логическия тип.
    public static func entry(atPath path: String, name: String? = nil) -> FileEntry? {
        var lst = stat()
        guard lstat(path, &lst) == 0 else { return nil }
        let displayName = name ?? (path as NSString).lastPathComponent
        let isLink = (lst.st_mode & S_IFMT) == S_IFLNK
        var st = lst
        var type: LogicalType = .data
        var target: String?
        var isDir = (lst.st_mode & S_IFMT) == S_IFDIR

        if isLink {
            target = try? FileManager.default.destinationOfSymbolicLink(atPath: path)
            if stat(path, &st) != 0 {
                type = .brokenLink
            } else {
                isDir = (st.st_mode & S_IFMT) == S_IFDIR
                if isDir, isRecursive(link: path) { type = .recursiveLink }
            }
        }

        if type == .data {
            if displayName == "." { type = .currentFolder }
            else if displayName == ".." { type = .dotFolder }
            else if isDir {
                type = access(path, W_OK) == 0 ? .folder : .nonWritableFolder
            } else if (st.st_mode & S_IFMT) == S_IFREG, (st.st_mode & 0o111) != 0 {
                type = .executable
            }
        }

        return FileEntry(
            name: displayName, path: path, type: type, isDirectory: isDir, isSymlink: isLink,
            linkTarget: target, size: UInt64(max(0, lst.st_size)),
            modified: Date(timeIntervalSince1970: TimeInterval(lst.st_mtim.tv_sec)),
            mode: UInt16(lst.st_mode & 0o7777),
            owner: ownerName(lst.st_uid), group: groupName(lst.st_gid))
    }

    /// Връзка към папка, която е предшественик на собственото си място (цикъл).
    static func isRecursive(link: String) -> Bool {
        let parent = ((link as NSString).deletingLastPathComponent as NSString).resolvingSymlinksInPath
        let target = (link as NSString).resolvingSymlinksInPath
        return parent == target || parent.hasPrefix(target == "/" ? "/" : target + "/")
    }

    static func ownerName(_ uid: uid_t) -> String {
        if let pw = getpwuid(uid) { return String(cString: pw.pointee.pw_name) }
        return String(uid)
    }

    static func groupName(_ gid: gid_t) -> String {
        if let gr = getgrgid(gid) { return String(cString: gr.pointee.gr_name) }
        return String(gid)
    }
}

// MARK: - Атрибути във формат `ls -l` (изглед „attributes“)

public enum AttributeFormatter {
    public static func modeString(_ e: FileEntry) -> String {
        var s = e.isSymlink ? "l" : (e.isDirectory ? "d" : "-")
        let m = Int(e.mode)
        let bits: [(Int, Character)] = [(0o400, "r"), (0o200, "w"), (0o100, "x"),
                                        (0o040, "r"), (0o020, "w"), (0o010, "x"),
                                        (0o004, "r"), (0o002, "w"), (0o001, "x")]
        for (mask, ch) in bits { s.append(m & mask != 0 ? ch : "-") }
        var chars = Array(s)
        if m & 0o4000 != 0 { chars[3] = m & 0o100 != 0 ? "s" : "S" }
        if m & 0o2000 != 0 { chars[6] = m & 0o010 != 0 ? "s" : "S" }
        if m & 0o1000 != 0 { chars[9] = m & 0o001 != 0 ? "t" : "T" }
        return String(chars)
    }

    public static func line(_ e: FileEntry, now: Date = Date()) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        // като ls: скорошни файлове с час, по-стари с година
        df.dateFormat = abs(now.timeIntervalSince(e.modified)) < 180 * 86400 ? "MMM dd HH:mm" : "MMM dd  yyyy"
        var name = e.name
        if let t = e.linkTarget { name += " -> \(t)" }
        return "\(modeString(e)) \(e.owner) \(e.group) \(e.size) \(df.string(from: e.modified)) \(name)"
    }
}
