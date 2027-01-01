import Foundation

/// Копира или мести файл или цяла папка под ново, свободно име
/// (преработка на `dosync.c`). Никога не презаписва и не слива.
public struct SyncEngine {
    private let fm = FileManager.default
    private var errors: [String] = []

    private init() {}

    // MARK: Имена

    /// `generate_NewPath`: `a.txt` -> `a_1.txt`; `archive` -> `archive_1`; точка в началото не е разширение.
    public static func generateNewPath(_ oldPath: String) -> String {
        let ns = oldPath as NSString
        let name = ns.lastPathComponent
        var first = oldPath, last = ""
        if let dot = name.lastIndex(of: "."), dot != name.startIndex,
           name.index(after: dot) != name.endIndex {
            let dir = ns.deletingLastPathComponent
            let stem = String(name[..<dot])
            first = dir.isEmpty ? stem : (oldPath.hasPrefix("/") && dir == "/" ? "/" + stem : dir + "/" + stem)
            last = String(name[dot...])
        }
        var i = 0
        while true {
            i += 1
            let candidate = "\(first)_\(i)\(last)"
            var st = stat()
            if lstat(candidate, &st) != 0 { return candidate }
        }
    }

    // MARK: Старт

    /// Връща грешките; празен списък значи, че всичко е пренесено. При
    /// местене източникът се трие само ако няма грешки.
    public static func run(from source: String, to target: String, move: Bool = false) -> [String] {
        let src = (source as NSString).standardizingPath
        let dst = (target as NSString).standardizingPath

        var st = stat()
        guard lstat(src, &st) == 0 else { return ["\(src): the source does not exist"] }
        if st.st_mode & S_IFMT == S_IFDIR, (dst + "/").hasPrefix(src + "/") { return ["the target is inside the source: \(dst)"] }
        var dstStat = stat()
        if lstat(dst, &dstStat) == 0 { return ["\(dst): already exists"] }
        // бърз път: rename в същата файлова система
        if move && rename(src, dst) == 0 { return [] }

        var engine = SyncEngine()
        engine.copyItem(src, dst)
        if move && engine.errors.isEmpty {
            do { try engine.fm.removeItem(atPath: src) }
            catch { engine.errors.append("\(src): \(error.localizedDescription)") }
        }
        return engine.errors
    }

    // MARK: Ядро

    private mutating func copyItem(_ src: String, _ dst: String) {
        var st = stat()
        guard lstat(src, &st) == 0 else { errors.append("\(src): lstat failed"); return }
        do {
            switch st.st_mode & S_IFMT {
            case S_IFDIR:
                try fm.createDirectory(atPath: dst, withIntermediateDirectories: false)
                for name in try fm.contentsOfDirectory(atPath: src).sorted() { copyItem(src + "/" + name, dst + "/" + name) }
                copyAttributes(src, dst)
            case S_IFLNK:
                try fm.createSymbolicLink(atPath: dst, withDestinationPath: try fm.destinationOfSymbolicLink(atPath: src))
            default:
                try fm.copyItem(atPath: src, toPath: dst)
                copyAttributes(src, dst)
            }
        } catch {
            errors.append("\(dst): \(error.localizedDescription)")
        }
    }

    private func copyAttributes(_ src: String, _ dst: String) {
        var st = stat()
        guard stat(src, &st) == 0 else { return }
        _ = chmod(dst, st.st_mode & 0o7777)
        var times = [timeval(tv_sec: st.st_atim.tv_sec, tv_usec: 0), timeval(tv_sec: st.st_mtim.tv_sec, tv_usec: 0)]
        _ = utimes(dst, &times)
    }
}
