// Порт на dtlogin/verify.c: Verify, setDt, userEnv, systemEnv, getGroups, groupMember
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// ПОВЕДЕНИЕТО Е 1:1. Verify() НЕ проверява паролата (това е Authenticate); само
// събира uid, групите, командата и средата на сесията.
//
// Особености, запазени от C:
//  - файлът lastsession се чете с fgets(), т.е. РЕДЪТ ВКЛЮЧВА завършващия '\n'.
//    access("/път\n", X_OK) пропада, така че запис с нов ред на края никога не се
//    ползва и се пада към altDtStart. Работи само файл БЕЗ завършващ нов ред.
//  - setDt() ползва фиксирано име на приложение "Dtlogin" (не "DisplayManager")
//  - userEnv() променя d.sessionType (dtlite -> NOTIFY_DTLITE, xdmMode -> NOTIFY_XDM)
//    СЛЕД като командата е вече избрана
//  - групите са тези от getgrent() по членство в gr_mem (не getgrouplist), първата е gid
// Махнати: BYPASSLOGIN, AthenaWidgets (crypt във Verify), __AFS, AUDIT, AIX и
// Solaris (login_defaults, OPENWINHOME).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// NOTIFY_* от vgproto.h
public enum Notify {
    public static let ok = 0
    public static let abort = 1
    public static let restart = 2
    public static let abortDisplay = 3
    public static let noWindows = 4
    public static let langChange = 5
    public static let failsafe = 6
    public static let passwdExpired = 7
    public static let dtlite = 8
    public static let dt = 9
    public static let xdm = 10
    public static let badSecLevel = 11
    public static let lastDt = 12
    // Нови: бутонът Shutdown... на екрана за вход
    public static let shutdown = 13
    public static let reboot = 14
    public static let altDts = 20
}

public struct GreetInfo {
    public var name: String
    public var password: String?
    public var string: String?
    public init(name: String, password: String? = nil, string: String? = nil) {
        self.name = name; self.password = password; self.string = string
    }
}

public struct VerifyInfo: Equatable {
    public var uid: Int
    public var groups: [gid_t]
    public var argv: [String]
    public var userEnviron: ProcessEnvironment
    public var systemEnviron: ProcessEnvironment
}

public struct GroupEntry: Equatable {
    public var gid: gid_t
    public var name: String
    public var members: [String]
    public init(gid: gid_t, name: String, members: [String]) {
        self.gid = gid; self.name = name; self.members = members
    }
}

public protocol GroupDatabase {
    /// setgrent/getgrent/endgrent
    func allGroups() -> [GroupEntry]
}

public struct SystemGroupDatabase: GroupDatabase {
    public init() {}
    public func allGroups() -> [GroupEntry] {
        setgrent()
        defer { endgrent() }
        var out: [GroupEntry] = []
        while let g = getgrent() {
            var members: [String] = []
            if var m = g.pointee.gr_mem {
                while let name = m.pointee {
                    members.append(String(cString: name))
                    m += 1
                }
            }
            let name = g.pointee.gr_name.map { String(cString: $0) } ?? ""
            out.append(GroupEntry(gid: g.pointee.gr_gid, name: name, members: members))
        }
        return out
    }
}

public final class Verifier {
    public static let lastSessionFile = "/.dt/sessions/lastsession"
    public static let ngroups = 65536            // NGROUPS (Linux)
    private static let maxPathLength = 1024      // MAXPATHLEN

    public var config: DmConfig
    /// languageList (глобалният низ от MakeLangList)
    public var languageList: String
    /// XresourceDB (ресурсите на сесията); nil ако не са заредени
    public var resourceDB: ResourceDatabase?
    /// getenv()
    public var environment: (String) -> String?
    public var users: UserDatabase
    public var groups: GroupDatabase
    private let logger: Logger

    public init(config: DmConfig, languageList: String = "", resourceDB: ResourceDatabase? = nil,
                environment: @escaping (String) -> String? = { n in getenv(n).map { String(cString: $0) } },
                users: UserDatabase = SystemUserDatabase(),
                groups: GroupDatabase = SystemGroupDatabase(), logger: Logger = .shared) {
        self.config = config
        self.languageList = languageList
        self.resourceDB = resourceDB
        self.environment = environment
        self.users = users
        self.groups = groups
        self.logger = logger
    }

    // MARK: Verify

    /// nil при неуспех (в C: връща 0).
    public func verify(display d: ManagedDisplay, greet: GreetInfo) -> VerifyInfo? {
        logger.debug("Verify(): \(greet.name)\n")

        guard let p = users.passwd(named: greet.name), !greet.name.isEmpty else {
            logger.debug("Can't get user information for \(greet.name)\n")
            return nil
        }
        logger.debug("User information for \(greet.name) acquired\n")

        let uid = Int(p.uid)
        let groupIDs = getGroups(name: greet.name, gid: p.gid)
        let home = p.dir
        let shell = p.shell
        let session = d.resources.session

        var argv: [String]? = nil
        let notifyDt = d.sessionType > Notify.altDts ? Notify.altDts : d.sessionType

        func addSession() {
            if let s = session { argv = ProcessEnvironment.parseArgs(argv ?? [], s) }
        }

        switch notifyDt {
        case Notify.dt, Notify.ok:
            addSession()
        case Notify.altDts:
            if let found = setDt(d, argv, notifyDt) { argv = found }
            else {
                argv = nil
                if session != nil { addSession(); logger.debug("No Startup file \n") }
            }
        case Notify.lastDt:
            if let last = readLastSession(home: home) {
                if access(last, X_OK) != 0 {
                    if let found = setDt(d, argv, notifyDt) { argv = found }
                    else {
                        argv = nil
                        if session != nil { addSession() }
                    }
                } else {
                    argv = ProcessEnvironment.parseArgs(argv ?? [], last)
                }
            } else {
                if let found = setDt(d, argv, notifyDt) { argv = found }
                else {
                    argv = nil
                    if session != nil {
                        addSession()
                        logger.debug("No AltDestops in the resources file \n")
                    }
                }
            }
        default:
            break
        }

        if let s = greet.string { argv = ProcessEnvironment.parseArgs(argv ?? [], s) }
        if argv == nil { argv = ProcessEnvironment.parseArgs([], "xsession") }

        let userEnviron = userEnv(d, user: greet.name, home: home, shell: shell)
        logger.debug("User environment:\n")
        userEnviron.print(to: { logger.debug($0 + "\n") })
        let systemEnviron = systemEnv(d, user: greet.name, home: home)
        logger.debug("System environment:\n")
        systemEnviron.print(to: { logger.debug($0 + "\n") })
        logger.debug("End of environments\n")

        return VerifyInfo(uid: uid, groups: groupIDs, argv: argv ?? [],
                          userEnviron: userEnviron, systemEnviron: systemEnviron)
    }

    /// fgets(last_sess, MAXPATHLEN, f): най-много 1023 знака или до първия '\n' ВКЛЮЧИТЕЛНО.
    /// nil, ако файлът не може да се отвори; "" ако е празен.
    private func readLastSession(home: String) -> String? {
        guard let bytes = readFileBytes(home + Verifier.lastSessionFile) else { return nil }
        var line: [UInt8] = []
        for b in bytes {
            if line.count >= Verifier.maxPathLength - 1 { break }
            line.append(b)
            if b == 10 { break }
        }
        return String(decoding: line, as: UTF8.self)
    }

    // MARK: setDt

    /// nil ако няма съвпадение (в C: NULL).
    func setDt(_ d: ManagedDisplay, _ argv: [String]?, _ dtType: Int) -> [String]? {
        guard let db = resourceDB else {
            logger.debug("Verify - No resources \n")
            return nil
        }
        func lookup(_ name: String, _ cls: String) -> String? {
            db.get(name: "Dtlogin." + name, class: "Dtlogin." + cls)
        }

        if dtType == Notify.lastDt {
            if let count = lookup("altDts", "AltDts") {
                let n = ResourceValue.cInt(count)
                var i = 0
                while i < n {
                    if let start = lookup("altDtStart\(i + 1)", "AltDtStart\(i + 1)") {
                        logger.debug("Start up file is \(start)\n")
                        return ProcessEnvironment.parseArgs(argv ?? [], start)
                    }
                    i += 1
                }
            }
        } else {
            let requested = d.sessionType - Notify.altDts
            if let start = lookup("altDtStart\(requested)", "AltDtStart\(requested)") {
                logger.debug("Start up file is \(start)\n")
                return ProcessEnvironment.parseArgs(argv ?? [], start)
            }
        }
        return nil
    }

    // MARK: среди

    private func addExports(_ env: inout ProcessEnvironment) {
        for name in config.exportList {
            if let value = environment(name) { env.set(name, value) }
        }
    }

    /// userEnv (променя d.sessionType, виж бележката най-горе)
    func userEnv(_ d: ManagedDisplay, user: String, home: String, shell: String) -> ProcessEnvironment {
        let r = d.resources
        var env = ProcessEnvironment()
        env.set("LOGNAME", user)
        addExports(&env)
        env.set("DISPLAY", d.name)
        env.set("HOME", home)
        env.set("USER", user)
        if let path = r.userPath, !path.isEmpty { env.set("PATH", path) }
        env.set("SHELL", shell)
        if let tz = config.timeZone, !tz.isEmpty { env.set("TZ", tz) }

        var langList: String? = nil
        if let l = r.langList, !l.isEmpty { langList = l }
        else if !languageList.isEmpty { langList = languageList }

        if !d.language.isEmpty {
            var language = d.language
            LanguageList.setLang(displayLanguage: &language, env: &env, langList: langList)
            d.language = language
        }
        if d.displayType.location != .local { env.set("XFORCE_INTERNET", "True") }
        if let e = r.environStr, !e.isEmpty { env.parse(e) }

        if r.dtlite { d.sessionType = Notify.dtlite }
        else if r.xdmMode { d.sessionType = Notify.xdm }

        switch d.sessionType {
        case Notify.dtlite:
            logger.debug("Setting SESSIONTYPE to 'dtlite'.\n")
            env.set("SESSIONTYPE", "dtlite")
        case Notify.xdm:
            logger.debug("Setting SESSIONTYPE to 'xdm'.\n")
            env.set("SESSIONTYPE", "xdm")
        case Notify.dt:
            logger.debug("Setting SESSIONTYPE to 'dt'.\n")
            env.set("SESSIONTYPE", "dt")
        default:
            logger.debug("SESSIONTYPE NOT set.\n")
        }
        return env
    }

    /// systemEnv
    func systemEnv(_ d: ManagedDisplay, user: String?, home: String?) -> ProcessEnvironment {
        let r = d.resources
        var env = ProcessEnvironment()
        addExports(&env)

        if let tz = environment("TZ") { env.set("TZ", tz) }
        else if let tz = config.timeZone, !tz.isEmpty { env.set("TZ", tz) }

        env.set("DISPLAY", d.name)
        if let h = home { env.set("HOME", h) }
        if let u = user { env.set("USER", u) }
        if let p = r.systemPath { env.set("PATH", p) }
        if let s = r.systemShell { env.set("SHELL", s) }

        var langList: String? = nil
        if let l = r.langList, !l.isEmpty { langList = l }
        else if !languageList.isEmpty { langList = languageList }

        if !d.language.isEmpty {
            var language = d.language
            LanguageList.setLang(displayLanguage: &language, env: &env, langList: langList)
            d.language = language
        }
        if d.displayType.location != .local { env.set("XFORCE_INTERNET", "True") }
        return env
    }

    // MARK: групи

    /// groupMember
    static func groupMember(_ name: String, _ members: [String]) -> Bool { members.contains(name) }

    /// getGroups: първата е gid, после всяка група, в която потребителят е в gr_mem.
    func getGroups(name: String, gid: gid_t) -> [gid_t] {
        var result: [gid_t] = [gid]
        for g in groups.allGroups() {
            if result.contains(g.gid) { continue }
            if Verifier.groupMember(name, g.members) {
                if result.count >= Verifier.ngroups {
                    logger.error("\(name) belongs to more than \(Verifier.ngroups) groups, \(g.name) ignored\n")
                } else {
                    result.append(g.gid)
                }
            }
        }
        return result
    }
}
