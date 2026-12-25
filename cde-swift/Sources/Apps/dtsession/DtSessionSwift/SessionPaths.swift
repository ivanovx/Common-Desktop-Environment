// Where the session is restored from and saved to (dtsession SmGlobals.c:
// SetRestorePath, InitializeGenericSession, InitializeSpecificSession,
// SetSysDefaults, SetSavePath, UndoSetSavePath; DtSvc SmCreateDirs.c).
//
//   ~/.dt/sessions/{current,home}/   dtsession.db (or the older dt.session),
//                                    dt.resources, dt.settings
//   ~/.dt/sessions/sessionetc, sessionexit
//   <config>/<LANG>/sys.session      first login (no saved session)

import DtSvcCore
import DtsessionX11
import Foundation

enum SessionType {
    case current, home, defaultSession
}

enum SessionFiles {
    static let clientDatabase = "dtsession.db"
    static let clientFile = "dt.session"
    static let resources = "dt.resources"
    static let settings = "dt.settings"
    static let systemClients = "sys.session"
    static let systemResources = "sys.resources"
    static let current = "current"
    static let home = "home"
    static let old = "old"
    static let system = "system"
    static let sessionsDirectory = "sessions"
    static let displayDirectory = "display"
    static let etc = "sessionetc"
    static let exit = "sessionexit"
    static let runningLock = "dtsession_running"
}

private func makeDirectory(_ path: String) -> Bool { SessionDirectories.make(path) }

private func exists(_ path: String) -> Bool {
    var st = stat()
    return stat(path, &st) == 0
}

struct SessionPaths {
    /// The directory holding current/ and home/ (`smGD.savePath`).
    var savePath = ""
    var clientPath = ""
    var resourcePath = ""
    var settingPath = ""
    var type = SessionType.defaultSession
    /// "current", "home" or "system" (`smGD.restoreSession`).
    var restoreSession = SessionFiles.system
    /// -norestore: no paths at all.
    var compatibilityMode = false
    /// False when savePath is the generic ~/.dt/sessions.
    var displaySpecific = true

    var etcPath: String { savePath + "/" + SessionFiles.etc }
    var exitPath: String { savePath + "/" + SessionFiles.exit }

    // Directories moved aside by prepareSave, for undoSave.
    private var savedDirectory = ""
    private var savedOldDirectory = ""
    private var savedTemporaryDirectory = ""

    // MARK: - restore (`SetRestorePath`)

    /// `option` is the -session argument (current, home, display-current,
    /// display-home), nil for the generic choice.
    static func restore(display: OpaquePointer, option: String?, noRestore: Bool) -> SessionPaths {
        var paths = SessionPaths()
        if noRestore {
            paths.compatibilityMode = true
            return paths
        }
        if let option, paths.initializeSpecific(option, display) {
            // done
        } else {
            paths.initializeGeneric(display)
        }
        paths.displaySpecific = (paths.savePath as NSString).lastPathComponent != SessionFiles.sessionsDirectory
        return paths
    }

    /// `InitializeGenericSession`: current if it has a client database,
    /// else home, else the system defaults.
    private mutating func initializeGeneric(_ display: OpaquePointer) {
        savePath = Self.createDtDirectories(display) ?? ""
        for (name, kind) in [(SessionFiles.current, SessionType.current), (SessionFiles.home, .home)] {
            let directory = savePath + "/" + name + "/"
            guard let database = [SessionFiles.clientDatabase, SessionFiles.clientFile]
                .map({ directory + $0 }).first(where: exists) else { continue }
            clientPath = database
            resourcePath = directory + SessionFiles.resources
            settingPath = directory + SessionFiles.settings
            dropMissingResourceFiles()
            type = kind
            restoreSession = name
            return
        }
        setSystemDefaults()
    }

    /// `InternSessionDir` + `InitializeSpecificSession`.
    private mutating func initializeSpecific(_ option: String, _ display: OpaquePointer) -> Bool {
        let directory: String, name: String
        switch option {
        case SessionFiles.current: (directory, name) = (SessionFiles.sessionsDirectory, SessionFiles.current)
        case SessionFiles.home: (directory, name) = (SessionFiles.sessionsDirectory, SessionFiles.home)
        case "display-home": (directory, name) = (SessionFiles.displayDirectory, SessionFiles.home)
        case "display-current": (directory, name) = (SessionFiles.displayDirectory, SessionFiles.current)
        default: return false
        }
        let atom = XInternAtom(display, "_DT_RESTORE_DIR", 0)
        var bytes = Array(directory.utf8)
        XChangeProperty(display, XRootWindow(display, 0), atom, Atom(31), 8, PropModeReplace, &bytes, Int32(bytes.count))
        XFlush(display)

        restoreSession = name
        initializePaths(name, display)
        let genericHome = userHomeDirectory().path + "/.dt/sessions/home"
        let sessionDirectory = savePath + "/" + name
        switch option {
        case SessionFiles.home:
            if clientPath.isEmpty {
                if !exists(savePath) && !makeDirectory(savePath) {
                    fputs("dtsession-swift: cannot create the session directory \(savePath)\n", stderr)
                }
                setSystemDefaults()
            }
            type = .home
        case SessionFiles.current:
            if clientPath.isEmpty, !setAlternate(sessionDirectory, savePath + "/" + SessionFiles.home, makeDirectory: true) {
                setSystemDefaults()
            }
            type = .current
        case "display-home":
            if !exists(sessionDirectory) {
                fputs("dtsession-swift: creating the new home session \(sessionDirectory)\n", stderr)
            }
            if clientPath.isEmpty, !setAlternate(sessionDirectory, genericHome, makeDirectory: true) {
                setSystemDefaults()
            }
            type = .home
        default: // display-current
            if !exists(sessionDirectory) {
                fputs("dtsession-swift: creating the new current session \(sessionDirectory)\n", stderr)
            }
            if clientPath.isEmpty,
               !setAlternate(sessionDirectory, savePath + "/" + SessionFiles.home, makeDirectory: false),
               !setAlternate(sessionDirectory, genericHome, makeDirectory: true) {
                setSystemDefaults()
            }
            type = .current
        }
        restoreSession = name
        return true
    }

    /// `InitializePaths`.
    private mutating func initializePaths(_ name: String, _ display: OpaquePointer) {
        savePath = Self.createDtDirectories(display) ?? ""
        let directory = savePath + "/" + name + "/"
        settingPath = directory + SessionFiles.settings
        resourcePath = directory + SessionFiles.resources
        clientPath = [SessionFiles.clientDatabase, SessionFiles.clientFile].map { directory + $0 }.first(where: exists) ?? ""
    }

    /// `SetAlternateSession`: a missing session is copied from `alternate`
    /// (when it has a client database) or created empty.
    private mutating func setAlternate(_ session: String, _ alternate: String, makeDirectory make: Bool) -> Bool {
        if exists(session) {
            // It exists without a client database: a new user session.
            setSystemDefaults()
            return true
        }
        let candidates = [SessionFiles.clientDatabase, SessionFiles.clientFile].map { alternate + "/" + $0 }
        guard let database = candidates.first(where: exists) else {
            guard make else { return false }
            guard makeDirectory(session) else {
                fputs("dtsession-swift: cannot create the session directory \(session)\n", stderr)
                return false
            }
            setSystemDefaults()
            return true
        }
        do {
            try FileManager.default.copyItem(atPath: alternate, toPath: session)
        } catch {
            return false
        }
        clientPath = session + "/" + (database.hasSuffix(SessionFiles.clientDatabase)
            ? SessionFiles.clientDatabase : SessionFiles.clientFile)
        return true
    }

    /// `SetResSet`.
    private mutating func dropMissingResourceFiles() {
        if !exists(resourcePath) { resourcePath = "" }
        if !exists(settingPath) { settingPath = "" }
    }

    /// `SetSysDefaults`: the system sys.session for $LANG, else for C.
    private mutating func setSystemDefaults() {
        resourcePath = ""
        settingPath = ""
        type = .defaultSession
        restoreSession = SessionFiles.system
        let lang = ProcessInfo.processInfo.environment["LANG"] ?? ""
        let first = (lang.isEmpty ? "" : "/" + lang) + "/" + SessionFiles.systemClients
        if let path = CDEPaths.qualify(first) {
            clientPath = path
        } else if !lang.isEmpty, let path = CDEPaths.qualify("/C/" + SessionFiles.systemClients) {
            clientPath = path
        } else {
            fputs("dtsession-swift: No defaults files exist.  No applications will be restarted.\n", stderr)
            clientPath = ""
        }
    }

    // MARK: - ~/.dt (`_DtCreateDtDirs`)

    /// The session directory, created when it has to be.
    static func createDtDirectories(_ display: OpaquePointer) -> String? {
        SessionDirectories.create(home: userHomeDirectory().path,
                                  displayName: XDisplayString(display).map { String(cString: $0) },
                                  restoreDirectory: restoreDirectoryProperty(display))
    }

    private static func restoreDirectoryProperty(_ display: OpaquePointer) -> String? {
        let atom = XInternAtom(display, "_DT_RESTORE_DIR", 0)
        var type = Atom(0), format: Int32 = 0, count: UInt = 0, after: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        guard XGetWindowProperty(display, XRootWindow(display, 0), atom, 0, 1_000_000, 0, 0, &type, &format,
                                 &count, &after, &data) == Success, let data else { return nil }
        defer { XFree(data) }
        guard type != 0, format == 8, count > 0 else { return nil }
        return String(decoding: UnsafeBufferPointer(start: data, count: Int(count)), as: UTF8.self)
    }

    // MARK: - saving (`SetSavePath`, `UndoSetSavePath`)

    /// Prepares the directory a save goes to; the previous one becomes
    /// "<dir>.old". Leaving a home session (`leavingHome`) only moves
    /// "current" aside, so the next login starts the home session.
    /// False when the directories cannot be made.
    mutating func prepareSave(display: OpaquePointer, toHome: Bool, leavingHome: Bool) -> Bool {
        savedDirectory = ""
        savedOldDirectory = ""
        savedTemporaryDirectory = ""
        guard let base = Self.createDtDirectories(display) else {
            fputs("dtsession-swift: cannot create the session directories\n", stderr)
            clearPaths()
            return false
        }
        savePath = base
        restoreSession = toHome ? SessionFiles.home : SessionFiles.current
        let directory = base + "/" + restoreSession
        if leavingHome && !toHome {
            if exists(directory) {
                savedDirectory = directory
                archive(directory)
            }
            clearPaths()
            return true
        }
        savedDirectory = directory
        if exists(directory) { archive(directory) }
        guard makeDirectory(directory) else {
            fputs("dtsession-swift: cannot create the session directory \(directory)\n", stderr)
            clearPaths()
            return false
        }
        clientPath = directory + "/" + SessionFiles.clientDatabase
        settingPath = directory + "/" + SessionFiles.settings
        resourcePath = directory + "/" + SessionFiles.resources
        return true
    }

    /// <dir> becomes <dir>.old; an older <dir>.old moves to a temporary
    /// name that `pruneBackups` removes.
    private mutating func archive(_ directory: String) {
        let old = directory + "." + SessionFiles.old
        if exists(old) {
            savedOldDirectory = old
            let temporary = Self.temporaryName(savePath + "/" + restoreSession + ".")
            if rename(old, temporary) == 0 { savedTemporaryDirectory = temporary }
        }
        _ = rename(directory, old)
    }

    private mutating func clearPaths() {
        clientPath = ""
        settingPath = ""
        resourcePath = ""
    }

    /// A cancelled save puts the directories back.
    mutating func undoSave() {
        guard !savedDirectory.isEmpty else { return }
        try? FileManager.default.removeItem(atPath: savedDirectory)
        if !savedOldDirectory.isEmpty {
            _ = rename(savedOldDirectory, savedDirectory)
            if !savedTemporaryDirectory.isEmpty { _ = rename(savedTemporaryDirectory, savedOldDirectory) }
        }
        savedDirectory = ""
    }

    /// `PruneSessionDirectory`: with more than `keep` backups of the saved
    /// session ("<session>.XXXXXX", not "<session>.old"), the oldest goes,
    /// after the DiscardCommand properties saved in it have run. They name
    /// files under "<session>", so the backup is put there while they run.
    /// C looks for "curr." because of an old tempnam() prefix and so never
    /// pruned "current" backups since mkstemp(); the full prefix is used here.
    /// A current session that ends with a home session chosen for the next
    /// login moves "current" to "current.old" when a home session exists.
    func pruneBackups(keep: Int, shuttingDown: Bool, startsHomeNext: Bool,
                      runDiscardCommands: (String) -> Void) {
        guard !savePath.isEmpty, !restoreSession.isEmpty else { return }
        let fileManager = FileManager.default
        let prefix = restoreSession + "."
        let oldName = prefix + SessionFiles.old
        var count = 0
        var oldest: (path: String, time: Int) = ("", Int.max)
        for name in (try? fileManager.contentsOfDirectory(atPath: savePath)) ?? []
        where name.hasPrefix(prefix) && name != oldName {
            let path = savePath + "/" + name
            var st = stat()
            guard stat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { continue }
            count += 1
            if Int(st.st_mtim.tv_sec) < oldest.time { oldest = (path, Int(st.st_mtim.tv_sec)) }
        }
        if count > keep, !oldest.path.isEmpty {
            let session = savePath + "/" + restoreSession
            let aside = Self.temporaryName(savePath + "/" + prefix)
            if rename(session, aside) == 0 {
                if rename(oldest.path, session) == 0 {
                    runDiscardCommands(session + "/" + SessionFiles.clientDatabase)
                    try? fileManager.removeItem(atPath: session)
                }
                _ = rename(aside, session)
            }
        }

        if shuttingDown && type == .current && startsHomeNext
            && exists(savePath + "/" + SessionFiles.home) {
            let current = savePath + "/" + SessionFiles.current
            let old = current + "." + SessionFiles.old
            if exists(old) {
                try? fileManager.removeItem(atPath: old)
                _ = rename(current, old)
            }
        }
    }

    /// A free "<prefix>XXXXXX" name, as mkstemp gives.
    static func temporaryName(_ prefix: String) -> String {
        let letters = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        while true {
            let name = prefix + String((0..<6).map { _ in letters.randomElement()! })
            if !exists(name) { return name }
        }
    }
}
