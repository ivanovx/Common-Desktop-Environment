import Foundation

/// Филтър на файловете (Filter.c). Стойността по подразбиране на `hiddenTypes`
/// е `DEFAULT_FILTER` = "DOT_FILE,DOT_FOLDER,CURRENT_FOLDER".
public struct FileFilter: Equatable, Sendable {
    public static let defaultTypes: Set<LogicalType> = [.dotFile, .dotFolder, .currentFolder]

    /// Шаблон за имена (glob, като `fnmatch`); "*" = всички.
    public var pattern = "*"
    /// Покажи скритите (dot) файлове.
    public var showHidden = false
    /// `matchFlag == true`: типовете в `types` се СКРИВАТ; `false`: само те се показват.
    public var matchFlag = true
    public var types: Set<LogicalType> = FileFilter.defaultTypes

    public init() {}

    public func isVisible(_ e: FileEntry) -> Bool {
        // Класификация за филтриране: dot-записите имат предимство пред типа на файла.
        var filterTypes: Set<LogicalType> = [e.type]
        if e.name == "." { filterTypes.insert(.currentFolder) }
        else if e.name == ".." { filterTypes.insert(.dotFolder) }
        else if e.isDotEntry { filterTypes.insert(.dotFile) }

        if e.name == "." || e.name == ".." {
            // „.“ и „..“ се управляват само от списъка с типове
            let listed = !types.isDisjoint(with: filterTypes)
            return matchFlag ? !listed : listed
        }
        if e.isDotEntry && !showHidden { return false }

        let listed = !types.isDisjoint(with: filterTypes.subtracting(showHidden ? [.dotFile] : []))
        if matchFlag ? listed : !listed { return false }

        // Шаблонът важи за файловете; папките остават видими, за да може навигация.
        if !e.isDirectory, pattern != "*", !pattern.isEmpty {
            return fnmatch(pattern, e.name, 0) == 0
        }
        return true
    }
}

public struct SortSpec: Equatable, Sendable {
    public var order: SortOrder = .alphabetical
    public var direction: SortDirection = .ascending
    public init(order: SortOrder = .alphabetical, direction: SortDirection = .ascending) {
        self.order = order; self.direction = direction
    }

    /// Реда по `order`; при равенство – по име. „..“ остава винаги първо.
    public func sorted(_ entries: [FileEntry]) -> [FileEntry] {
        func nameLess(_ a: FileEntry, _ b: FileEntry) -> Bool {
            let r = a.name.compare(b.name, options: [.caseInsensitive])
            return r == .orderedSame ? a.name < b.name : r == .orderedAscending
        }
        func primaryLess(_ a: FileEntry, _ b: FileEntry) -> Bool? {
            switch order {
            case .alphabetical: return nil
            case .fileType: return a.type == b.type ? nil : a.type.rawValue < b.type.rawValue
            case .date: return a.modified == b.modified ? nil : a.modified < b.modified
            case .size: return a.size == b.size ? nil : a.size < b.size
            }
        }
        let parent = entries.filter { $0.name == ".." || $0.name == "." }
        var rest = entries.filter { $0.name != ".." && $0.name != "." }
        rest.sort { a, b in
            let asc: Bool
            if let p = primaryLess(a, b) { asc = p } else { asc = nameLess(a, b) }
            if direction == .ascending { return asc }
            // descending: обръща сравнението, но не за равните
            if let p = primaryLess(b, a) { return p }
            return nameLess(b, a)
        }
        return parent.sorted { $0.name < $1.name } + rest
    }
}

public enum DirectoryListing {
    public enum ListError: Error, CustomStringConvertible {
        case cannotRead(String, String)
        public var description: String {
            switch self { case let .cannotRead(p, why): return "Не мога да прочета \(p): \(why)" }
        }
    }

    /// Чете директория. Както в Directory.c, „..“ се добавя за всяка директория освен корена
    /// (или освен `restrictedRoot`, ако режимът е ограничен).
    public static func read(_ path: String, filter: FileFilter = FileFilter(),
                            sort: SortSpec = SortSpec(), restrictedRoot: String? = nil) throws -> [FileEntry] {
        let names: [String]
        do { names = try FileManager.default.contentsOfDirectory(atPath: path) }
        catch { throw ListError.cannotRead(path, error.localizedDescription) }

        var entries: [FileEntry] = []
        for n in names {
            if let e = FileClassifier.entry(atPath: (path as NSString).appendingPathComponent(n), name: n) {
                entries.append(e)
            }
        }
        let canonical = (path as NSString).standardizingPath
        let rootStd = restrictedRoot.map { ($0 as NSString).standardizingPath }
        let atTop = canonical == "/" || canonical == rootStd
        if !atTop {
            let parentPath = (canonical as NSString).deletingLastPathComponent
            if let parent = FileClassifier.entry(atPath: parentPath.isEmpty ? "/" : parentPath, name: "..") {
                entries.append(parent)
            }
        }
        return sort.sorted(entries.filter(filter.isVisible))
    }
}

// MARK: - Итеративен път (IconicPath.c)

public enum IconicPath {
    /// `/home/ivan/src` -> [("/", "/"), ("/home", "home"), ("/home/ivan", "ivan"), ("/home/ivan/src", "src")].
    /// При `restrictedRoot` компонентите над корена се скриват.
    public static func components(of path: String, restrictedRoot: String? = nil)
        -> [(path: String, label: String)]
    {
        let std = (path as NSString).standardizingPath
        var result: [(String, String)] = [("/", "/")]
        var acc = ""
        for part in std.split(separator: "/") {
            acc += "/" + part
            result.append((acc, String(part)))
        }
        if let root = restrictedRoot.map({ ($0 as NSString).standardizingPath }),
           let i = result.firstIndex(where: { $0.0 == root }) {
            result = Array(result[i...])
        }
        return result
    }

    public static func parent(of path: String, restrictedRoot: String? = nil) -> String? {
        let std = (path as NSString).standardizingPath
        if std == "/" { return nil }
        if let r = restrictedRoot, std == (r as NSString).standardizingPath { return nil }
        let p = (std as NSString).deletingLastPathComponent
        return p.isEmpty ? "/" : p
    }
}
