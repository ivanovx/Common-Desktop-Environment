#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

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
