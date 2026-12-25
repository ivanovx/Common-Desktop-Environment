// Порт на dtlogin/resource.c: InitResources, ReinitResources, SetAppName,
// LoadDMResources, LoadDisplayResources, GetResource, getFullFileName, CleanUpName
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// Вместо глобални променливи и таблици със смъкнати указатели (boffset):
// типизирани структури DmConfig и DisplayResources.
// Стойностите по подразбиране са тези на Linux сборката от Makefile
// (prefix /usr/dt, /etc/dt, /var/dt); Solaris клоновете (#ifdef sun) са махнати.
//
// Разлики от C:
//  - _ExpandLang() е от libDtSvc (няма я в dtlogin): реализирани са стандартните
//    %L (език), %l (език без територия), %t (територия), %c (кодова таблица).
//  - Проверка за "extra arguments" се логва като едно съобщение.
//  - GetSysParms() (fontpath.c) е портнат като SysParms.read() във FontPath.swift.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// MARK: пътища и стойности по подразбиране

public struct BuildPaths: Equatable {
    public var installationTop = "/usr/dt"    // CDE_INSTALLATION_TOP
    public var configurationTop = "/etc/dt"   // CDE_CONFIGURATION_TOP
    public var dataTop = "/usr/dt"            // CDE_DATA_TOP
    public var logfilesTop = "/var/dt"        // CDE_LOGFILES_TOP
    public init() {}

    var configSearchPath: String { "\(configurationTop)/config:\(installationTop)/config" }
}

public struct ResourceDefaults: Equatable {
    public var paths = BuildPaths()
    public var serverLine = ":0 Local local /usr/bin/X :0"
    public var xrdbProgram = "/usr/bin/xrdb"
    public var cppProgram = "/lib/cpp"
    public var userPath = "/usr/local/bin:/usr/bin:/bin:/usr/bin"
    public var systemPath = "/usr/local/bin:/usr/bin:/bin:/usr/bin"
    public var systemShell = "/bin/sh"
    public var failsafeClient = "/usr/bin/xterm"
    public var authName = "MIT-MAGIC-COOKIE-1"
    public var sysParmsFile = "/etc/TIMEZONE"
    public var udpPort = "177"                // регистриран XDMCP порт
    public var networkDevice = "/dev/dtremote"
    public var configFileName = "Xconfig"
    public init() {}

    var authDir: String { paths.logfilesTop }
    var session: String { paths.installationTop + "/bin/Xsession" }
    var chooser: String { paths.installationTop + "/bin/dtchooser" }
    var greeter: String { paths.installationTop + "/bin/dtgreet" }
    var keyFile: String { paths.configurationTop + "/Xkeys" }

    /// DEF_PM_PATH / DEF_BM_PATH: конфигурация, после данни; %L, после C.
    func iconSearchPath(first: String, second: String) -> String {
        var parts: [String] = []
        for top in [paths.configurationTop, paths.dataTop] {
            for lang in ["%L", "C"] {
                let base = "\(top)/appconfig/icons/\(lang)/%B"
                parts += ["\(base)%M.\(first)", "\(base)%M.\(second)", base]
            }
        }
        return parts.joined(separator: ":")
    }
    var pmSearchPath: String { iconSearchPath(first: "pm", second: "bm") }
    var bmSearchPath: String { iconSearchPath(first: "bm", second: "pm") }
}

// MARK: конфигурация на демона

/// Глобалните променливи от resource.c. `DmConfig()` е състоянието на нулирани
/// глобални (не стойностите по подразбиране: те се прилагат при зареждане).
public struct DmConfig: Equatable {
    public var configFile: String?
    public var servers: String?
    public var requestPort = 0
    public var debugLevel = 0
    public var errorLogFile: String?
    public var errorLogSize = 0
    public var daemonMode = false
    public var quiet = false
    public var pidFile: String?
    public var lockPidFile = false
    public var authDir: String?
    public var autoRescan = false
    public var removeDomainname = false
    public var keyFile: String?
    public var accessFile: String?
    public var exportList: [String] = []
    public var timeZone: String?
    public var fontPathHead: String?
    public var fontPathTail: String?
    public var sysParmsFile: String?
    public var wakeupInterval = 0
    public var langListTimeout = 0
    public var networkDevice: String?
    // Няма ги в C:
    /// PAM услугата; nil = проверка направо през passwd/shadow, без PAM
    public var pamService: String?
    /// Потребителят, от чието име върви екранът за вход
    public var greeterUser: String?
    public var shutdownCommand: String?
    public var rebootCommand: String?
    /// true, ако session е зададен изрично (session_set)
    public var sessionSet = false

    public init() {}

    public var logConfig: LogConfig {
        LogConfig(errorLogFile: errorLogFile, errorLogSize: errorLogSize,
                  timeZone: timeZone, debugLevel: debugLevel)
    }
}

/// Ресурсите на един дисплей (полетата на struct display, зададени от ресурси).
public struct DisplayResources: Equatable {
    public var serverAttempts = 0, openDelay = 0, openRepeat = 0, openTimeout = 0
    public var startAttempts = 0, pingInterval = 0, pingTimeout = 0
    public var terminateServer = false, grabServer = false
    public var grabTimeout = 0, resetSignal = 0, termSignal = 0
    public var resetForAuth = false, authorize = false
    public var authNames: [String] = []
    public var authFile: String?
    public var resources: String?, xrdb: String?, cpp: String?
    public var setup: String?, startup: String?, reset: String?, session: String?
    public var userPath: String?, systemPath: String?, systemShell: String?
    public var failsafeClient: String?, userAuthDir: String?, chooser: String?
    /// LANG за сесията (най-много LANGUAGESIZE = 50 знака); "" ако няма
    public var language = ""
    public var langList: String?, environStr: String?
    public var dtlite = false, xdmMode = false
    public var verifyName: String?, pmSearchPath: String?, bmSearchPath: String?
    // Няма ги в C (там програмата на екрана е зашита в кода):
    public var greeter: String?
    public var allowShutdown = false, showUsers = false, showLanguage = false
    public init() {}
}

// MARK: преобразуване на стойности (GetResource)

enum ResourceValue {
    /// Празен низ значи "няма" (в C показалецът остава NULL).
    static func string(_ s: String) -> String? { s.isEmpty ? nil : s }

    /// atoi() над първите 49 знака.
    static func int(_ s: String) -> Int { cInt(String(s.prefix(49))) }

    /// true/on/yes и false/off/no; всичко друго оставя предишната стойност.
    static func bool(_ s: String, previous: Bool) -> Bool {
        switch String(s.prefix(49)).lowercased() {
        case "true", "on", "yes": return true
        case "false", "off", "no": return false
        default: return previous
        }
    }

    static func argv(_ s: String) -> [String] { ProcessEnvironment.words(s) }

    static func cInt(_ s: String) -> Int {
        var chars = s.drop(while: { $0 == " " || $0 == "\t" || $0 == "\n" })
        var negative = false
        if let f = chars.first, f == "-" || f == "+" {
            negative = f == "-"
            chars = chars.dropFirst()
        }
        var value = 0
        for ch in chars {
            guard let d = ch.wholeNumberValue, ch.isASCII else { break }
            let (m, o1) = value.multipliedReportingOverflow(by: 10)
            let (a, o2) = m.addingReportingOverflow(d)
            if o1 || o2 { return negative ? Int(Int32.min) : Int(Int32.max) }
            value = a
        }
        return negative ? -value : value
    }
}

/// CleanUpName: ':' и '.' стават '_'; най-много maxLength-1 знака.
public func cleanUpName(_ src: String, maxLength: Int) -> String {
    var out = ""
    var remaining = maxLength
    for ch in src {
        remaining -= 1
        if remaining <= 0 { break }
        out.append(ch == ":" || ch == "." ? "_" : ch)
    }
    return out
}

// MARK: зареждане

public final class ResourceLoader {
    public enum NameMode {
        case plain      // само търсене в конфигурационните директории
        case servers    // име с ':' е самият ред Xservers
        case resources  // може да съдържа %L и др.
    }

    public static let languageSize = 50   // LANGUAGESIZE

    public var defaults: ResourceDefaults
    public let logger: Logger
    public private(set) var db = ResourceDatabase()
    public private(set) var appName = "Dtlogin"
    public private(set) var config = DmConfig()

    /// Подмяна на GetSysParms() за часовата зона (за тестове). Ако е nil,
    /// се чете файлът sysParmsFile (виж SysParms в FontPath.swift).
    public var systemTimeZone: (() -> String?)? = nil
    /// getenv(); подменя се в тестове.
    public var environment: (String) -> String? = { name in
        getenv(name).map { String(cString: $0) }
    }

    private let originalArgv: [String]

    static let configTable: [ResourceOption] = [
        ResourceOption("-server", nil, .skipArg),
        ResourceOption("-udpPort", nil, .skipArg),
        ResourceOption("-error", nil, .skipArg),
        ResourceOption("-resources", nil, .skipArg),
        ResourceOption("-session", nil, .skipArg),
        ResourceOption("-debug", nil, .skipArg),
        ResourceOption("-xrm", nil, .skipArg),
        ResourceOption("-config", ".configFile", .sepArg),
    ]

    static let optionTable: [ResourceOption] = [
        ResourceOption("-server", ".servers", .sepArg),
        ResourceOption("-udpPort", ".requestPort", .sepArg),
        ResourceOption("-error", ".errorLogFile", .sepArg),
        ResourceOption("-resources", "*resources", .sepArg),
        ResourceOption("-session", "*session", .sepArg),
        ResourceOption("-debug", "*debugLevel", .sepArg),
        ResourceOption("-xrm", nil, .resArg),
        ResourceOption("-daemon", ".daemonMode", .noArg("true")),
        ResourceOption("-nodaemon", ".daemonMode", .noArg("false")),
        ResourceOption("-quiet", ".quiet", .noArg("true")),
    ]

    /// (име, клас) на ресурсите на демона, в реда на DmResources[] (за SetAppName)
    static let dmResourceNames: [(String, String)] = [
        ("servers", "Servers"), ("requestPort", "RequestPort"),
        ("debugLevel", "DebugLevel"), ("errorLogFile", "ErrorLogFile"),
        ("errorLogSize", "ErrorLogSize"), ("daemonMode", "DaemonMode"),
        ("quiet", "quiet"), ("pidFile", "PidFile"), ("lockPidFile", "LockPidFile"),
        ("authDir", "AuthDir"), ("autoRescan", "AutoRescan"),
        ("removeDomainname", "RemoveDomainname"), ("keyFile", "KeyFile"),
        ("accessFile", "AccessFile"), ("exportList", "ExportList"),
        ("timeZone", "TimeZone"), ("fontPathHead", "FontPathHead"),
        ("fontPathTail", "FontPathTail"), ("sysParmsFile", "SysParmsFile"),
        ("wakeupInterval", "WakeupInterval"), ("langListTimeout", "langListTimeout"),
        ("networkDevice", "NetworkDevice"), ("pamService", "PamService"),
        ("greeterUser", "GreeterUser"), ("shutdownCommand", "ShutdownCommand"),
        ("rebootCommand", "RebootCommand"),
    ]

    public init(argv: [String], defaults: ResourceDefaults = ResourceDefaults(),
                logger: Logger = .shared) {
        self.originalArgv = argv
        self.defaults = defaults
        self.logger = logger
    }

    /// InitResources
    public func initResources() { reinit() }

    /// ReinitResources: чете наново конфигурационния файл и командния ред.
    public func reinit() {
        // 1. само -config от командния ред
        var first = ResourceDatabase()
        let afterFirst = first.parseCommand(options: Self.configTable, appName: "Dtlogin",
                                            argv: originalArgv)
        db = first

        // 2. конфигурационен файл
        let defaultConfig = qualifyWithFirst(defaults.configFileName,
                                             searchPath: defaults.paths.configSearchPath)
        let given = db.get(name: "Dtlogin.configFile", class: "Dtlogin.ConfigFile")
        config.configFile = ResourceValue.string(given ?? defaultConfig ?? "")

        if let path = config.configFile, let fileDB = ResourceDatabase.load(path: path) {
            db = fileDB
        } else if afterFirst.count != originalArgv.count {
            logger.error(MessageFormat.format(
                logger.messages.message(set: 4, number: 26,
                    default: "Can not open configuration file %1$s\n"),
                [config.configFile ?? ""]))
        }

        // 3. командният ред има предимство пред файла
        setAppName()
        let rest = db.parseCommand(options: Self.optionTable, appName: appName, argv: afterFirst)

        config.sessionSet = db.get(name: "Dtlogin.session", class: "Dtlogin.Session") != nil

        if rest.count > 1 {
            let extras = rest.dropFirst().map { " \"\($0)\"" }.joined()
            logger.error(logger.messages.message(set: 4, number: 27,
                default: "Extra arguments on command line:") + extras + "\n")
        }
    }

    /// SetAppName: "Dtlogin" или "DisplayManager", според това кое присъства във файла.
    public func setAppName() {
        for (name, cls) in Self.dmResourceNames {
            if db.get(name: "Dtlogin.\(name)", class: "Dtlogin.\(cls)") != nil {
                appName = "Dtlogin"; return
            }
            if db.get(name: "DisplayManager.\(name)", class: "DisplayManager.\(cls)") != nil {
                appName = "DisplayManager"; return
            }
        }
    }

    // GetResource: стойност от базата или по подразбиране, с Debug() ред.
    private func lookup(_ name: String, _ cls: String, _ def: String) -> String {
        let value = db.get(name: name, class: cls) ?? def
        logger.debug("\(name)/\(cls) value \(value)\n")
        return value
    }

    /// LoadDMResources: зарежда `config` според базата.
    public func loadDMResources() {
        var c = config
        let app = appName
        let d = defaults

        func s(_ n: String, _ k: String, _ def: String) -> String? {
            ResourceValue.string(lookup("\(app).\(n)", "\(app).\(k)", def))
        }
        func i(_ n: String, _ k: String, _ def: String) -> Int {
            ResourceValue.int(lookup("\(app).\(n)", "\(app).\(k)", def))
        }
        func b(_ n: String, _ k: String, _ def: String, _ prev: Bool) -> Bool {
            ResourceValue.bool(lookup("\(app).\(n)", "\(app).\(k)", def), previous: prev)
        }

        c.servers = s("servers", "Servers", d.serverLine)
        c.requestPort = i("requestPort", "RequestPort", d.udpPort)
        c.debugLevel = i("debugLevel", "DebugLevel", "0")
        c.errorLogFile = s("errorLogFile", "ErrorLogFile", "")
        c.errorLogSize = i("errorLogSize", "ErrorLogSize", "50")
        c.daemonMode = b("daemonMode", "DaemonMode", "false", c.daemonMode)
        c.quiet = b("quiet", "quiet", "false", c.quiet)
        c.pidFile = s("pidFile", "PidFile", "")
        c.lockPidFile = b("lockPidFile", "LockPidFile", "true", c.lockPidFile)
        c.authDir = s("authDir", "AuthDir", d.authDir)
        c.autoRescan = b("autoRescan", "AutoRescan", "true", c.autoRescan)
        c.removeDomainname = b("removeDomainname", "RemoveDomainname", "true", c.removeDomainname)
        c.keyFile = s("keyFile", "KeyFile", d.keyFile)
        c.accessFile = s("accessFile", "AccessFile", "")
        c.exportList = ResourceValue.argv(lookup("\(app).exportList", "\(app).ExportList", ""))
        c.timeZone = s("timeZone", "TimeZone", "")
        c.fontPathHead = s("fontPathHead", "FontPathHead", "")
        c.fontPathTail = s("fontPathTail", "FontPathTail", "")
        c.sysParmsFile = s("sysParmsFile", "SysParmsFile", d.sysParmsFile)
        c.wakeupInterval = i("wakeupInterval", "WakeupInterval", "10")
        c.langListTimeout = i("langListTimeout", "langListTimeout", "30")
        c.networkDevice = s("networkDevice", "NetworkDevice", d.networkDevice)
        c.pamService = s("pamService", "PamService", "dtlogin")
        c.greeterUser = s("greeterUser", "GreeterUser", "")
        c.shutdownCommand = s("shutdownCommand", "ShutdownCommand", "/sbin/shutdown -h now")
        c.rebootCommand = s("rebootCommand", "RebootCommand", "/sbin/shutdown -r now")

        c.servers = fullFileName(c.servers, mode: .servers)
        c.keyFile = fullFileName(c.keyFile, mode: .plain)
        c.accessFile = fullFileName(c.accessFile, mode: .plain)

        if c.timeZone == nil {
            c.timeZone = systemTimeZone?()
                ?? SysParms.read(path: c.sysParmsFile, logger: logger).timeZone
        }
        config = c
    }

    /// LoadDisplayResources: ресурсите на един дисплей.
    /// `current` е досегашното състояние: непразен език се запазва.
    public func loadDisplayResources(displayName: String, displayClass: String?,
                                     current: DisplayResources = DisplayResources())
        -> DisplayResources
    {
        logger.debug("Loading display resources for \(displayName)\n")

        let dpyName = cleanUpName(displayName, maxLength: 512)
        let dpyClass = cleanUpName(displayClass ?? displayName, maxLength: 512)
        let app = appName
        let d = defaults
        var r = current
        let languageDefault = environment("LANG") ?? ""

        func s(_ n: String, _ k: String, _ def: String) -> String? {
            ResourceValue.string(lookup("\(app).\(dpyName).\(n)", "\(app).\(dpyClass).\(k)", def))
        }
        func i(_ n: String, _ k: String, _ def: String) -> Int {
            ResourceValue.int(lookup("\(app).\(dpyName).\(n)", "\(app).\(dpyClass).\(k)", def))
        }
        func b(_ n: String, _ k: String, _ def: String, _ prev: Bool) -> Bool {
            ResourceValue.bool(lookup("\(app).\(dpyName).\(n)", "\(app).\(dpyClass).\(k)", def),
                               previous: prev)
        }

        r.serverAttempts = i("serverAttempts", "ServerAttempts", "1")
        r.openDelay = i("openDelay", "OpenDelay", "5")
        r.openRepeat = i("openRepeat", "OpenRepeat", "5")
        r.openTimeout = i("openTimeout", "OpenTimeout", "30")
        r.startAttempts = i("startAttempts", "StartAttempts", "4")
        r.pingInterval = i("pingInterval", "PingInterval", "5")
        r.pingTimeout = i("pingTimeout", "PingTimeout", "5")
        r.terminateServer = b("terminateServer", "TerminateServer", "false", r.terminateServer)
        r.grabServer = b("grabServer", "GrabServer", "true", r.grabServer)
        r.grabTimeout = i("grabTimeout", "GrabTimeout", "3")
        r.resetSignal = i("resetSignal", "Signal", "1")      // SIGHUP
        r.termSignal = i("termSignal", "Signal", "15")       // SIGTERM
        r.resetForAuth = b("resetForAuth", "ResetForAuth", "false", r.resetForAuth)
        r.authorize = b("authorize", "Authorize", "true", r.authorize)
        r.authNames = ResourceValue.argv(lookup(
            "\(app).\(dpyName).authName", "\(app).\(dpyClass).AuthName", d.authName))
        r.authFile = s("authFile", "AuthFile", "")
        r.resources = s("resources", "Resources", "")
        r.xrdb = s("xrdb", "Xrdb", d.xrdbProgram)
        r.cpp = s("cpp", "Cpp", d.cppProgram)
        r.setup = s("setup", "Setup", "")
        r.startup = s("startup", "Startup", "")
        r.reset = s("reset", "Reset", "")
        r.session = s("session", "Session", d.session)
        r.userPath = s("userPath", "Path", d.userPath)
        r.systemPath = s("systemPath", "Path", d.systemPath)
        r.systemShell = s("systemShell", "Shell", d.systemShell)
        r.failsafeClient = s("failsafeClient", "FailsafeClient", d.failsafeClient)
        r.userAuthDir = s("userAuthDir", "UserAuthDir", d.authDir)
        r.chooser = s("chooser", "Chooser", d.chooser)
        let loadedLanguage = s("language", "Language", languageDefault) ?? ""
        r.langList = s("languageList", "LanguageList", "")
        r.environStr = s("environment", "Environment", "")
        r.dtlite = b("dtlite", "Dtlite", "false", r.dtlite)
        r.xdmMode = b("xdmMode", "XdmMode", "false", r.xdmMode)
        r.verifyName = s("authenticationName", "AuthenticationName", "")
        r.pmSearchPath = s("pmSearchPath", "PmSearchPath", d.pmSearchPath)
        r.bmSearchPath = s("bmSearchPath", "bmSearchPath", d.bmSearchPath)
        r.greeter = s("greeter", "Greeter", d.greeter)
        r.allowShutdown = b("allowShutdown", "AllowShutdown", "true", r.allowShutdown)
        r.showUsers = b("showUsers", "ShowUsers", "true", r.showUsers)
        r.showLanguage = b("showLanguage", "ShowLanguage", "false", r.showLanguage)

        // Непразният досегашен език печели пред заредения.
        if current.language.isEmpty {
            r.language = String(loadedLanguage.prefix(Self.languageSize))
        } else {
            r.language = current.language
        }

        r.resources = fullFileName(r.resources, mode: .resources, lang: r.language)
        r.setup = fullFileName(r.setup, mode: .plain)
        r.startup = fullFileName(r.startup, mode: .plain)
        r.reset = fullFileName(r.reset, mode: .plain)
        r.session = fullFileName(r.session, mode: .plain)
        r.failsafeClient = fullFileName(r.failsafeClient, mode: .plain)
        return r
    }

    // MARK: имена на файлове

    private func qualify(_ name: String) -> String? {
        qualifyWithFirst(name, searchPath: defaults.paths.configSearchPath)
    }

    /// getFullFileName
    public func fullFileName(_ name: String?, mode: NameMode, lang: String? = nil) -> String? {
        guard let name = name else { return nil }
        if name.hasPrefix("/") { return name }

        switch mode {
        case .plain:
            return qualify(name)
        case .servers:
            return name.contains(":") ? name : qualify(name)
        case .resources:
            guard name.contains("%") else { return qualify(name) }

            var expanded = Self.expandLang(name, lang ?? "C")
            var found = qualify(expanded)
            if found == nil {
                expanded = Self.expandLang(name, "C")
                found = qualify(expanded)
                if found == nil { return nil }
            }
            // директорията от намереното + оригиналното име (с %L), както в C
            let dirPart = String(found!.dropLast(expanded.count))
            return dirPart + name
        }
    }

    /// Заменя _ExpandLang(): %L целият език, %l без територия, %t територия,
    /// %c кодова таблица, %% е '%'. Непознато остава непроменено.
    public static func expandLang(_ template: String, _ lang: String) -> String {
        var language = lang
        var territory = ""
        var codeset = ""
        if let dot = language.firstIndex(of: ".") {
            codeset = String(language[language.index(after: dot)...])
            language = String(language[..<dot])
        }
        if let us = language.firstIndex(of: "_") {
            territory = String(language[language.index(after: us)...])
            language = String(language[..<us])
        }

        var out = ""
        var it = template.makeIterator()
        while let ch = it.next() {
            guard ch == "%" else { out.append(ch); continue }
            guard let spec = it.next() else { out.append("%"); break }
            switch spec {
            case "L": out += lang
            case "l": out += language
            case "t": out += territory
            case "c": out += codeset
            case "%": out.append("%")
            default: out.append("%"); out.append(spec)
            }
        }
        return out
    }
}
