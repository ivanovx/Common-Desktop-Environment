#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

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
