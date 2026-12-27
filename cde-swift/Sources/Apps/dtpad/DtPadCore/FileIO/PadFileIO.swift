import Foundation

public enum PadFileIO {
    /// `DtEditorSetContentsFromFile`/`InsertFromFile`: класифицира файла и чете съдържанието.
    /// Невалиден UTF-8 се чете като ISO-8859-1 (и се записва обратно по същия начин – без загуба).
    public static func load(_ path: String) -> LoadedFile {
        var st = stat()
        if stat(path, &st) != 0 {
            return .init(status: errno == ENOENT ? .nonexistentFile : .noFileAccess, text: nil, encoding: .utf8)
        }
        switch st.st_mode & S_IFMT {
        case S_IFDIR: return .init(status: .directory, text: nil, encoding: .utf8)
        case S_IFCHR: return .init(status: .charSpecialFile, text: nil, encoding: .utf8)
        case S_IFBLK: return .init(status: .blockModeFile, text: nil, encoding: .utf8)
        default: break
        }
        guard access(path, R_OK) == 0, var data = FileManager.default.contents(atPath: path) else {
            return .init(status: .unreadableFile, text: nil, encoding: .utf8)
        }
        var nulls = false
        if data.contains(0) { data.removeAll { $0 == 0 }; nulls = true }
        var enc = TextEncoding.utf8
        let text: String
        if let s = String(data: data, encoding: .utf8) { text = s }
        else { text = String(data: data, encoding: .isoLatin1) ?? ""; enc = .latin1 }
        let status: LoadStatus = nulls ? .nullsRemoved : (access(path, W_OK) != 0 ? .readOnlyFile : .ok)
        return .init(status: status, text: text, encoding: enc)
    }

    /// `DtEditorSaveContentsToFile`: записва на място (запазва права и inode), като оригинала.
    public static func save(_ text: String, to path: String, overwrite: Bool,
                            encoding: TextEncoding = .utf8) -> SaveStatus {
        var st = stat()
        if stat(path, &st) == 0 {
            if (st.st_mode & S_IFMT) == S_IFDIR { return .directory }
            if !overwrite { return .fileExists }
        }
        let data: Data
        if encoding == .latin1, let d = text.data(using: .isoLatin1) { data = d }
        else { data = Data(text.utf8) }

        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o666)
        guard fd >= 0 else { return map(errno) }
        defer { close(fd) }
        var offset = 0
        while offset < data.count {
            let n = data.withUnsafeBytes { write(fd, $0.baseAddress! + offset, data.count - offset) }
            if n < 0 { if errno == EINTR { continue }; return map(errno) }
            offset += n
        }
        return .ok
    }

    private static func map(_ e: Int32) -> SaveStatus {
        switch e {
        case EACCES, EPERM: return .noPermission
        case ENOENT, ENOTDIR: return .noSuchDirectory
        case ENOSPC, EDQUOT: return .noSpace
        case EROFS: return .readOnlyFilesystem
        case EISDIR: return .directory
        default: return .other(e)
        }
    }

    // MARK: PanicSave (AddPound)

    /// Добавя '#' пред името и в края му; без име -> `#UNTITLED#`.
    public static func addPound(_ name: String?) -> String {
        guard let name = name, !name.isEmpty else { return "#UNTITLED#" }
        let ns = name as NSString
        let dir = name.contains("/") ? ns.deletingLastPathComponent + "/" : ""
        var base = "#" + ns.lastPathComponent
        if !base.hasSuffix("#") { base += "#" }
        return (name.hasPrefix("/") && dir == "//" ? "/" : dir) + base
    }

    /// Име за аварийно запазване: до три опита (`#f#`, `##f##`, ...); `nil`, ако всички са заети.
    public static func panicSavePath(for fileName: String?) -> String? {
        var candidate = fileName
        for _ in 0..<3 {
            candidate = addPound(candidate)
            var st = stat()
            if stat(candidate!, &st) != 0 { return candidate }
        }
        return nil
    }
}
