import Foundation

public enum OverwritePolicy: Sendable { case overwrite, rename, skip }

/// Опциите на `dtfile_copy` (main_dtcopy.c / dosync.c), които са реализирани тук.
public struct SyncOptions: Sendable {
    public var dryRun = false            // -n
    public var keepNew = false           // -kn: не заменяй по-нови целеви файлове
    public var keepOld: [String] = []    // -ko: шаблони за имена, които никога не се заменят
    public var dontDelete = false        // -nd: не трий излишното в целта (режим „merge“)
    public var dontAdd = false           // -na: не добавяй липсващи
    public var dontReplace = false       // -nr: не заменяй съществуващи
    public var forceCopies = false       // -fc: символичните връзки се копират като файлове
    public var copyTop = false           // -ct: копира самата папка в целта (target/<име>)
    public var move = false              // -move/-mv: след успешно копиране изтрива източника
    public var defaultOverwrite: OverwritePolicy = .overwrite
    public init() {}
}

public struct SyncReport: Equatable, Sendable {
    public var files = 0
    public var directories = 0
    public var deleted = 0
    public var skipped = 0
    public var errors: [String] = []
    public var ok: Bool { errors.isEmpty }
    public init() {}
}

/// Преработка на `dosync.c` + политиката за презаписване от `main_dtcopy.c`.
public final class SyncEngine {
    public var options: SyncOptions
    /// Вика се, когато целта вече съществува и ще бъде заменена (като диалога „Overwrite“).
    public var confirmReplace: ((_ source: String, _ target: String, _ isDirectory: Bool) -> OverwritePolicy)?
    /// Лог за режим verbose.
    public var log: ((String) -> Void)?

    private let fm = FileManager.default
    private var report = SyncReport()

    public init(options: SyncOptions = SyncOptions()) { self.options = options }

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

    @discardableResult
    public func run(from source: String, to target: String) -> SyncReport {
        report = SyncReport()
        let src = (source as NSString).standardizingPath
        var dst = (target as NSString).standardizingPath

        var st = stat()
        guard lstat(src, &st) == 0 else { return fail("\(src): източникът не съществува") }
        let srcIsDir = (st.st_mode & S_IFMT) == S_IFDIR

        var dstIsDir = false
        var dstStat = stat()
        if lstat(dst, &dstStat) == 0 { dstIsDir = (dstStat.st_mode & S_IFMT) == S_IFDIR }

        // -ct (или файл към съществуваща папка): резултатът е target/<име>
        if (options.copyTop || !srcIsDir) && dstIsDir { dst += "/" + (src as NSString).lastPathComponent }

        if src == dst { return fail("източникът и целта съвпадат: \(src)") }
        if srcIsDir && (dst + "/").hasPrefix(src + "/") { return fail("целта е вътре в източника: \(dst)") }
        if options.move && !options.dryRun && lstat(dst, &dstStat) != 0 {
            // бърз път: rename в същата файлова система
            if rename(src, dst) == 0 {
                report.files += srcIsDir ? 0 : 1
                if srcIsDir { report.directories += 1 }
                return report
            }
        }

        syncItem(src, dst)

        if options.move && !options.dryRun && report.ok {
            do { try fm.removeItem(atPath: src); report.deleted += 1 }
            catch { report.errors.append("\(src): \(error.localizedDescription)") }
        }
        return report
    }

    private func fail(_ msg: String) -> SyncReport {
        report.errors.append(msg)
        return report
    }

    // MARK: Ядро

    private func exists(_ p: String) -> (exists: Bool, isDir: Bool, mtime: Date) {
        var st = stat()
        guard lstat(p, &st) == 0 else { return (false, false, .distantPast) }
        return (true, (st.st_mode & S_IFMT) == S_IFDIR, Date(timeIntervalSince1970: TimeInterval(st.st_mtim.tv_sec)))
    }

    private func syncItem(_ src: String, _ dst: String) {
        var sst = stat()
        guard lstat(src, &sst) == 0 else { report.errors.append("\(src): lstat неуспешен"); return }
        var isLink = (sst.st_mode & S_IFMT) == S_IFLNK
        var isDir = (sst.st_mode & S_IFMT) == S_IFDIR
        if isLink && options.forceCopies {
            if stat(src, &sst) == 0 { isLink = false; isDir = (sst.st_mode & S_IFMT) == S_IFDIR }
        }
        let t = exists(dst)

        if isDir {
            syncDirectory(src, dst, existing: t)
        } else {
            syncLeaf(src, dst, isLink: isLink, srcMtime: Date(timeIntervalSince1970: TimeInterval(sst.st_mtim.tv_sec)), existing: t)
        }
    }

    private func syncDirectory(_ src: String, _ dst: String, existing t: (exists: Bool, isDir: Bool, mtime: Date)) {
        if !t.exists {
            if options.dontAdd { report.skipped += 1; return }
            log?("mkdir \(dst)")
            if !options.dryRun {
                do { try fm.createDirectory(atPath: dst, withIntermediateDirectories: false) }
                catch { report.errors.append("\(dst): \(error.localizedDescription)"); return }
            }
            report.directories += 1
        } else if !t.isDir {
            // файл на мястото на папка
            if options.dontReplace { report.skipped += 1; return }
            guard resolveConflict(src, dst, isDirectory: true) else { return }
            if !options.dryRun {
                do { try fm.createDirectory(atPath: dst, withIntermediateDirectories: false) }
                catch { report.errors.append("\(dst): \(error.localizedDescription)"); return }
            }
            report.directories += 1
        }

        let children = ((try? fm.contentsOfDirectory(atPath: src)) ?? []).sorted()
        for c in children { syncItem(src + "/" + c, dst + "/" + c) }

        if !options.dontDelete, t.exists, t.isDir {
            let srcSet = Set(children)
            for extra in ((try? fm.contentsOfDirectory(atPath: dst)) ?? []).sorted() where !srcSet.contains(extra) {
                log?("delete \(dst)/\(extra)")
                if !options.dryRun {
                    do { try fm.removeItem(atPath: dst + "/" + extra) }
                    catch { report.errors.append("\(dst)/\(extra): \(error.localizedDescription)"); continue }
                }
                report.deleted += 1
            }
        }
        if !options.dryRun { copyAttributes(src, dst) }
    }

    private func syncLeaf(_ src: String, _ dst: String, isLink: Bool, srcMtime: Date,
                          existing t: (exists: Bool, isDir: Bool, mtime: Date)) {
        let name = (dst as NSString).lastPathComponent
        if !t.exists {
            if options.dontAdd { report.skipped += 1; return }
        } else {
            if options.dontReplace { report.skipped += 1; return }
            if options.keepNew && t.mtime >= srcMtime { report.skipped += 1; return }
            if options.keepOld.contains(where: { fnmatch($0, name, 0) == 0 }) { report.skipped += 1; return }
            guard resolveConflict(src, dst, isDirectory: t.isDir) else { return }
        }
        log?("copy \(src) -> \(dst)")
        if !options.dryRun {
            do {
                if exists(dst).exists { try fm.removeItem(atPath: dst) }
                if isLink {
                    try fm.createSymbolicLink(atPath: dst, withDestinationPath: try fm.destinationOfSymbolicLink(atPath: src))
                } else {
                    try fm.copyItem(atPath: src, toPath: dst)
                    copyAttributes(src, dst)
                }
            } catch {
                report.errors.append("\(dst): \(error.localizedDescription)")
                return
            }
        }
        report.files += 1
    }

    /// Решава какво да се прави със съществуваща цел. `false` = пропусни този елемент.
    private func resolveConflict(_ src: String, _ dst: String, isDirectory: Bool) -> Bool {
        let policy = confirmReplace?(src, dst, isDirectory) ?? options.defaultOverwrite
        switch policy {
        case .overwrite:
            if !options.dryRun, isDirectory {
                try? fm.removeItem(atPath: dst)
            }
            return true
        case .rename:
            // „rename existing“: съществуващата цел се премества на `име_N.ext`
            if !options.dryRun {
                let moved = Self.generateNewPath(dst)
                if rename(dst, moved) != 0 {
                    report.errors.append("\(dst): преименуването неуспешно (\(String(cString: strerror(errno))))")
                    return false
                }
            }
            return true
        case .skip:
            report.skipped += 1
            return false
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
