import Foundation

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
        entries.reserveCapacity(names.count + 1)
        var accounts = AccountNames()
        let folder = (path as NSString).appendingPathComponent("")
        let prefix = folder.hasSuffix("/") ? folder : folder + "/"
        for n in names {
            if let e = FileClassifier.entry(atPath: prefix + n, name: n, accounts: &accounts) {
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
