import Foundation

/// Where the icons of the desktop sit, in whole grid cells.
///
/// Every icon has its own cell. Icons without a place are filled in from
/// the top-left corner downwards; placed icons keep their cell until the
/// user moves them, also when other icons come and go.
public struct DesktopLayout: Equatable, Sendable {
    public struct Cell: Hashable, Codable, Sendable {
        public var column: Int
        public var row: Int
        public init(column: Int, row: Int) {
            self.column = column
            self.row = row
        }
    }

    public private(set) var columns: Int
    public private(set) var rows: Int
    public private(set) var cells: [String: Cell]

    public init(columns: Int, rows: Int, cells: [String: Cell] = [:]) {
        self.columns = max(1, columns)
        self.rows = max(1, rows)
        self.cells = cells
    }

    /// Makes the layout hold exactly `names`.
    public mutating func update(names: [String], columns: Int? = nil, rows: Int? = nil) {
        self.columns = max(1, columns ?? self.columns)
        self.rows = max(1, rows ?? self.rows)
        var placed: [String: Cell] = [:]
        var taken = Set<Cell>()
        for name in names {
            guard let cell = cells[name], isInside(cell), taken.insert(cell).inserted else { continue }
            placed[name] = cell
        }
        for name in names where placed[name] == nil {
            let cell = firstFree(taken)
            taken.insert(cell)
            placed[name] = cell
        }
        cells = placed
    }

    /// Moves a group by whole cells. The group keeps its shape where it
    /// can; an icon whose new cell is occupied or outside goes to the
    /// nearest free one.
    public mutating func move(_ names: [String], columns deltaColumn: Int, rows deltaRow: Int) {
        let moving = names.filter { cells[$0] != nil }
        let group = Set(moving)
        guard !group.isEmpty, deltaColumn != 0 || deltaRow != 0 else { return }
        var taken = Set(cells.filter { !group.contains($0.key) }.values)
        for name in moving {
            let cell = cells[name]!
            let wanted = Cell(column: max(0, min(columns - 1, cell.column + deltaColumn)),
                              row: max(0, min(rows - 1, cell.row + deltaRow)))
            let target = nearestFree(to: wanted, taken)
            taken.insert(target)
            cells[name] = target
        }
    }

    /// Puts newly arrived icons near the place they were dropped or pasted at.
    public mutating func place(_ names: [String], near cell: Cell) {
        let group = Set(names)
        var taken = Set(cells.filter { !group.contains($0.key) }.values)
        for name in names {
            let target = nearestFree(to: cell, taken)
            taken.insert(target)
            cells[name] = target
        }
    }

    /// "Arrange icons": packs `names` in order, column by column.
    public mutating func arrange(_ names: [String]) {
        cells = [:]
        update(names: names)
    }

    public mutating func rename(_ old: String, to new: String) {
        if let cell = cells.removeValue(forKey: old) { cells[new] = cell }
    }

    public func name(at cell: Cell) -> String? { cells.first { $0.value == cell }?.key }

    /// The next icon in a direction, for the arrow keys.
    public func neighbour(of name: String, columns dx: Int, rows dy: Int) -> String? {
        guard let from = cells[name] else { return nil }
        var best: (name: String, score: Int)?
        for (other, cell) in cells where other != name {
            let x = cell.column - from.column, y = cell.row - from.row
            let forward = x * dx + y * dy
            guard forward > 0 else { continue }
            let sideways = abs(x * dy) + abs(y * dx)
            let score = forward + sideways * 3
            if best == nil || score < best!.score || (score == best!.score && other < best!.name) {
                best = (other, score)
            }
        }
        return best?.name
    }

    private func isInside(_ cell: Cell) -> Bool {
        (0..<columns).contains(cell.column) && (0..<rows).contains(cell.row)
    }

    private func firstFree(_ taken: Set<Cell>) -> Cell {
        for column in 0..<columns {
            for row in 0..<rows {
                let cell = Cell(column: column, row: row)
                if !taken.contains(cell) { return cell }
            }
        }
        // More icons than cells: continue past the right edge, still unique.
        var column = columns
        while true {
            for row in 0..<rows {
                let cell = Cell(column: column, row: row)
                if !taken.contains(cell) { return cell }
            }
            column += 1
        }
    }

    private func nearestFree(to wanted: Cell, _ taken: Set<Cell>) -> Cell {
        var best: (cell: Cell, distance: Int)?
        for column in 0..<columns {
            for row in 0..<rows {
                let cell = Cell(column: column, row: row)
                guard !taken.contains(cell) else { continue }
                let distance = (column - wanted.column) * (column - wanted.column)
                    + (row - wanted.row) * (row - wanted.row)
                if best == nil || distance < best!.distance { best = (cell, distance) }
            }
        }
        return best?.cell ?? firstFree(taken)
    }
}

/// `~/.dt/dtfile/desktop.json`: wallpaper, sort order and icon places.
public struct DesktopSettings: Codable, Equatable, Sendable {
    /// Full path; an empty string means "no picture, only the colour",
    /// nil that the user has not chosen yet.
    public var wallpaper: String?
    public var wallpaperMode = "fill"
    /// 0xRRGGBB shown without or around the picture.
    public var color: UInt32 = 0x3A6EA5
    public var sortOrder = SortOrder.alphabetical.rawValue
    public var icons: [String: DesktopLayout.Cell] = [:]

    public init() {}

    private enum CodingKeys: String, CodingKey { case wallpaper, wallpaperMode, color, sortOrder, icons }

    /// Missing keys take their defaults: the file may be older or hand-edited.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        wallpaper = try values.decodeIfPresent(String.self, forKey: .wallpaper)
        wallpaperMode = try values.decodeIfPresent(String.self, forKey: .wallpaperMode) ?? wallpaperMode
        color = try values.decodeIfPresent(UInt32.self, forKey: .color) ?? color
        sortOrder = try values.decodeIfPresent(String.self, forKey: .sortOrder) ?? sortOrder
        icons = try values.decodeIfPresent([String: DesktopLayout.Cell].self, forKey: .icons) ?? icons
    }

    public static func defaultPath(home: String) -> String { home + "/.dt/dtfile/desktop.json" }

    public static func load(from path: String) -> DesktopSettings? {
        FileManager.default.contents(atPath: path).flatMap { try? JSONDecoder().decode(DesktopSettings.self, from: $0) }
    }

    public func save(to path: String) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}

public enum DesktopFolder {
    /// XDG_DESKTOP_DIR from `user-dirs.dirs`, otherwise `~/Desktop`.
    public static func path(home: String, configHome: String? = nil) -> String {
        let file = (configHome ?? home + "/.config") + "/user-dirs.dirs"
        let fallback = home + "/Desktop"
        guard let data = FileManager.default.contents(atPath: file) else { return fallback }
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("XDG_DESKTOP_DIR=") else { continue }
            let value = line.dropFirst("XDG_DESKTOP_DIR=".count).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                .replacingOccurrences(of: "$HOME", with: home)
            let path = (value as NSString).standardizingPath
            // "$HOME/" switches the folder off; the whole home directory
            // is not something to spread over the desktop.
            return value.hasPrefix("/") && path != (home as NSString).standardizingPath ? path : fallback
        }
        return fallback
    }

    /// Backgrounds: the user's own, the installed pictures, CDE patterns.
    public static func wallpaperDirectories(home: String, installationTop: String?) -> [String] {
        let top = installationTop.flatMap { $0.isEmpty ? nil : $0 } ?? "/usr/dt"
        return [home + "/.dt/wallpapers", home + "/.dt/backdrops", top + "/wallpapers", "/etc/dt/backdrops",
                top + "/backdrops"]
    }
}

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
