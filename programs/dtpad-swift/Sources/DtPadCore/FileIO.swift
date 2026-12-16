import Foundation

/// Кодовете за грешка на `DtEditor*` функциите, използвани във fileIo.c, със съобщенията
/// от каталога dtpad.msg (set 6).
public enum LoadStatus: Equatable, Sendable {
    case ok
    case readOnlyFile
    case nonexistentFile
    case directory
    case charSpecialFile
    case blockModeFile
    case nullsRemoved
    case insufficientMemory
    case noFileAccess
    case unreadableFile
    case unknown

    /// Заредено ли е съдържанието (fileLoaded в LoadFile).
    public var loaded: Bool { self == .ok || self == .readOnlyFile || self == .nullsRemoved }

    public var message: String? {
        switch self {
        case .ok: return nil
        case .readOnlyFile: return "This file has been opened for reading only."
        case .nonexistentFile: return "This file does not exist."
        case .directory: return "Unable to edit a Directory."
        case .charSpecialFile: return "Unable to edit a character special device file."
        case .blockModeFile: return "Unable to edit a block mode device file."
        case .nullsRemoved: return "Embedded Nulls stripped from file."
        case .insufficientMemory: return "Unable to load file (insufficient memory)."
        case .noFileAccess: return "Unable to access file (can't determine its status)."
        case .unreadableFile: return "Unable to read from the file (probably no read permission)."
        case .unknown: return "Unable to read from the file (unknown reason)."
        }
    }
}

public enum SaveStatus: Equatable, Sendable {
    case ok
    case needsFileName
    case fileExists
    case directory
    case noPermission
    case noSuchDirectory
    case noSpace
    case readOnlyFilesystem
    case other(Int32)

    public var message: String? {
        switch self {
        case .ok: return nil
        case .needsFileName: return "No file name is associated with the text."
        case .fileExists: return "The file already exists."
        case .directory: return "Unable to write: the name is a directory."
        case .noPermission: return "Unable to write the file (no write permission)."
        case .noSuchDirectory: return "Unable to write the file (the directory does not exist)."
        case .noSpace: return "Unable to write the file (no space left on device)."
        case .readOnlyFilesystem: return "Unable to write the file (read-only file system)."
        case .other(let e): return "Unable to write the file (\(String(cString: strerror(e))))."
        }
    }
}

public enum TextEncoding: Equatable, Sendable { case utf8, latin1 }

public struct LoadedFile: Sendable {
    public var status: LoadStatus
    public var text: String?
    public var encoding: TextEncoding
}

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
