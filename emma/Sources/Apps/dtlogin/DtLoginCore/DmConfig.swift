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

    public init() {}

    public var logConfig: LogConfig {
        LogConfig(errorLogFile: errorLogFile, errorLogSize: errorLogSize,
                  timeZone: timeZone, debugLevel: debugLevel)
    }
}
