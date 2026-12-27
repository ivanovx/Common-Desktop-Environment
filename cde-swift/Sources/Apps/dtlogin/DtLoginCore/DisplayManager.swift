// Порт на dtlogin/dm.c: главният цикъл на демона и управлението на дисплеите
// (main, ScanServers, ParseDisplay [от file.c], RescanServers, RescanIfMod, StopAll,
//  WaitForChild, ProcessChildDeath, CheckDisplayStatus, StartDisplay, StopDisplay,
//  RestartDisplay, RegisterCloseOnFork, CloseOnFork, StorePid, dtMakeDefaultDir)
// и WaitForSomething от xdmcp.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// РАЗЛИКИ ОТ C (умишлени):
//  - сигналите и сокетите се чакат заедно (SignalPipe), така че сигнал не се губи
//  - KillDisplay() викаше kill(-1, SIGHUP), т.е. към ВСИЧКИ процеси, за дисплей без
//    процес. Тук се праща само при pid > 0.
//  - сесия, убита със сигнал, е отделен случай, а не код 0
//  - при спиране се чакат и процесите на дисплеите, за да затворят PAM сесиите си;
//    каквото не спре за 15 секунди, получава SIGKILL
//  - новите кодове `shutdown` и `reboot` (бутонът Shutdown... на екрана за вход)
// Махнати: getty върху конзолата (GETTYPATH не е дефиниран за Linux, значи и
// wakeupInterval), чакането от 5 секунди за getty при старт и от 30 секунди между
// две пускания (CheckRestartTime, MarkShutdownTime), SetTitle(), sun/AIX/SYSV.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Кодове на изход на процеса за дисплея (dm.h; последните два са нови)
public enum DisplayExit {
    public static let obeySession: Int32 = 0
    public static let remanage: Int32 = 1
    public static let unmanage: Int32 = 2
    public static let reserver: Int32 = 3
    public static let openFailed: Int32 = 4
    public static let suspend: Int32 = 5
    public static let shutdown: Int32 = 6
    public static let reboot: Int32 = 7
}

/// Работата в процеса на дисплея, след fork(). Връща DisplayExit.
public protocol SessionRunner {
    func manageSession(_ d: ManagedDisplay) -> Int32
    func runChooser(_ d: ManagedDisplay) -> Int32
}

public final class DisplayManager: XdmcpHost {
    public let loader: ResourceLoader
    public let logger: Logger
    public let displays: DisplayList
    public let sockets: XdmcpSockets
    public let access: AccessControl
    public let authorization: Authorization
    public let xserver: XServerManager
    public let chooserService: ChooserService
    public var xdmcp: XdmcpService?

    /// Създава се в детето, когато ресурсите на дисплея са вече заредени.
    public var makeRunner: (DisplayManager) -> SessionRunner
    public var users: UserDatabase = SystemUserDatabase()
    public var addressResolver: HostAddressResolver = SystemHostAddressResolver()
    /// XSetAuthorization (Xlib): подава ключовете в детето
    public var setXAuthorization: ([UInt8], [UInt8]) -> Void = { _, _ in }

    // Подменят се в тестовете.
    var sleepSeconds: (Int) -> Void = { s in if s > 0 { _ = sleep(UInt32(s)) } }
    var killProcess: (pid_t, Int32) -> Void = { pid, sig in _ = kill(pid, sig) }
    var forkProcess: () -> pid_t = { fork() }
    var startServer: (ManagedDisplay) -> Bool
    var runCommand: ([String]) -> Int32?
    var now: () -> Int = { Int(time(nil)) }

    public var config: DmConfig { loader.config }
    /// Глобалният languageList (резултат от MakeLangList)
    public internal(set) var languageList = "C"
    public internal(set) var pseudoUser = PseudoUser(uid: 0, gid: 1)
    public internal(set) var isStopping = false

    var serversModTime = 0
    var configModTime = 0
    var accessFileModTime = 0
    private var closeMask = Set<Int32>()
    var pidFd: Int32 = -1
    /// Докога да не се пускат екрани, защото машината се спира.
    var haltDeadline: Int?
    var stopDeadline: Int?

    public init(loader: ResourceLoader, displays: DisplayList, sockets: XdmcpSockets,
                access: AccessControl, authorization: Authorization, xserver: XServerManager,
                chooserService: ChooserService, logger: Logger = .shared,
                makeRunner: @escaping (DisplayManager) -> SessionRunner) {
        self.loader = loader
        self.displays = displays
        self.sockets = sockets
        self.access = access
        self.authorization = authorization
        self.xserver = xserver
        self.chooserService = chooserService
        self.makeRunner = makeRunner
        self.logger = logger
        startServer = { xserver.startServer($0) }
        runCommand = { argv in
            let environment = ProcessEnvironment(["PATH=/usr/sbin:/usr/bin:/sbin:/bin"])
            return ProcessLauncher(argv: argv, environment: environment).run(logger: logger).map { $0.exitCode ?? 255 }
        }
        logger.displayName = "main"

        sockets.registerCloseOnFork = { [unowned self] in self.registerCloseOnFork($0) }
        xserver.registerCloseOnFork = { [unowned self] in self.registerCloseOnFork($0) }
        xserver.closeOnFork = { [unowned self] in self.closeOnFork() }
    }

    // MARK: конфигурация

    /// Синхронизира зависимите обекти с новите ресурси (в C това са глобални).
    func applyConfig() {
        logger.config = config.logConfig
        access.accessFile = config.accessFile
        authorization.authDir = config.authDir
        xdmcp?.removeDomainname = config.removeDomainname
    }

    func setPseudoUser(_ user: PseudoUser) {
        pseudoUser = user
        xserver.pseudoUser = user
    }

    var nlsDirectory: String { loader.defaults.paths.dataTop + "/lib/nls/msg" }

    func message(_ number: Int, _ text: String, _ args: [String] = []) -> String {
        MessageFormat.format(logger.messages.message(set: 4, number: number, default: text), args)
    }

    // MARK: CloseOnFork

    public func registerCloseOnFork(_ fd: Int32) { closeMask.insert(fd) }

    public func closeOnFork() {
        for fd in closeMask { close(fd) }
        closeMask.removeAll()
    }

    // MARK: XdmcpHost

    public func setProtoDisplayAuthorization(_ pdpy: ProtoDisplay, authorizationName: [UInt8]) {
        authorization.setProtoDisplayAuthorization(pdpy, authorizationName: authorizationName)
    }

    // MARK: main

    /// main(): връща кода на изход. Работи като root; с debugLevel > 0 може и без.
    public func run(program: String) -> Int32 {
        umask(0o022)
        loader.initResources()
        setConfigFileTime()
        loader.loadDMResources()
        applyConfig()

        if config.debugLevel == 0 && getuid() != 0 {
            writeAll(fd: 2, MessageFormat.format(
                logger.messages.message(set: 2, number: 0, default: "Only root wants to run %1$s\n"), [program]))
            return 1
        }

        makeDefaultDirectories()
        logger.checkErrorFile()
        if config.debugLevel == 0 && config.daemonMode { Daemon.become() }

        let oldPid = storePid()
        if oldPid != 0 {
            let path = config.pidFile ?? ""
            logger.error(oldPid == -1
                ? message(13, "Can not create/lock pid file %1$s\n", [path])
                : message(14, "Can not lock pid file %1$s, another Dtlogin is running (pid %2$d)\n",
                          [path, String(oldPid)]))
            return 1
        }

        logger.initErrorLog()
        sockets.createWellKnownSockets(requestPort: config.requestPort, localHostname: LocalHost.name) {
            [weak self] name in self?.xdmcp?.registerHostname(name)
        }
        if sockets.xdmcpFd != -1 { xdmcp?.transport = UDPTransport(fd: sockets.xdmcpFd) }
        SignalPipe.install([SIGTERM, SIGINT, SIGHUP, SIGCHLD])

        if let nobody = users.passwd(named: "nobody") {
            setPseudoUser(PseudoUser(uid: nobody.uid, gid: nobody.gid))
        } else {
            setPseudoUser(PseudoUser(uid: 0, gid: 1))
        }

        setAccessFileTime()
        access.scan()
        makeLangList()
        scanServers()

        while sockets.anyWellKnownSockets || displays.anyDisplaysLeft { step() }
        unlockPidFile()
        logger.debug("Nothing left to do, exiting\n")
        return 0
    }
}
