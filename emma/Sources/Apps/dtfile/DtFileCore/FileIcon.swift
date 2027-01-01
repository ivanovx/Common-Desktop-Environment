import Foundation

/// Icon theme names ("|" separates fallbacks) for files.
public enum FileIcon {
    public static func key(for entry: FileEntry, home: String = "") -> String {
        switch entry.type {
        case .folder, .nonWritableFolder, .dotFolder, .currentFolder, .recursiveLink:
            if entry.path == home { return "user-home|folder" }
            if entry.isDirectory, (entry.path as NSString).deletingLastPathComponent == home,
               let name = userFolders[entry.name] { return name + "|folder|inode-directory" }
            return "folder|inode-directory|DtdirB"
        case .trash: return "user-trash|Dttrsh"
        case .brokenLink: return "inode-symlink|text-x-generic|Dtblink"
        case .executable where !isKnownDocument(entry.name): return "application-x-executable|Dtexec"
        case .executable, .data, .dotFile: return documentKey(entry.name)
        }
    }

    private static let userFolders = [
        "Documents": "folder-documents", "Downloads": "folder-download", "Music": "folder-music",
        "Pictures": "folder-pictures", "Videos": "folder-videos", "Templates": "folder-templates",
        "Public": "folder-publicshare", "Desktop": "user-desktop",
    ]

    private static let types: [(icon: String, extensions: Set<String>)] = [
        ("image-x-generic", ["png", "jpg", "jpeg", "gif", "bmp", "webp", "svg", "tif", "tiff", "xpm", "pm", "bm", "ico", "xcf"]),
        ("audio-x-generic", ["mp3", "ogg", "oga", "flac", "wav", "m4a", "aac", "opus", "mid"]),
        ("video-x-generic", ["mp4", "mkv", "avi", "mov", "webm", "ogv", "mpg", "mpeg", "wmv"]),
        ("package-x-generic", ["zip", "tar", "gz", "tgz", "bz2", "xz", "zst", "7z", "rar", "deb", "rpm", "iso", "jar"]),
        ("text-html", ["html", "htm", "xhtml"]),
        ("text-x-script", ["sh", "bash", "ksh", "csh", "py", "pl", "rb", "js", "ts", "lua", "swift", "c", "h", "cc",
                           "cpp", "hpp", "rs", "go", "java", "mk", "cmake"]),
        ("x-office-document", ["pdf", "ps", "odt", "doc", "docx", "rtf", "epub", "djvu"]),
        ("x-office-spreadsheet", ["ods", "xls", "xlsx", "csv"]),
        ("x-office-presentation", ["odp", "ppt", "pptx"]),
        ("font-x-generic", ["ttf", "otf", "pcf", "bdf", "woff", "woff2"]),
        ("text-x-generic", ["txt", "md", "log", "conf", "cfg", "ini", "json", "xml", "yaml", "yml", "toml", "dt"]),
    ]

    private static func isKnownDocument(_ name: String) -> Bool {
        let suffix = (name as NSString).pathExtension.lowercased()
        return types.contains { $0.extensions.contains(suffix) && $0.icon != "text-x-script" }
    }

    private static func documentKey(_ name: String) -> String {
        let suffix = (name as NSString).pathExtension.lowercased()
        let icon = types.first { $0.extensions.contains(suffix) }?.icon ?? "text-x-generic"
        return icon == "text-x-generic" ? "text-x-generic|Dtdata" : icon + "|text-x-generic|Dtdata"
    }
}
