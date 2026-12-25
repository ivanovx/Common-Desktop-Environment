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
    public private(set) var languageList = "C"
    public private(set) var pseudoUser = PseudoUser(uid: 0, gid: 1)
    public private(set) var isStopping = false

    private var serversModTime = 0
    private var configModTime = 0
    private var accessFileModTime = 0
    private var closeMask = Set<Int32>()
    private var pidFd: Int32 = -1
    /// Докога да не се пускат екрани, защото машината се спира.
    private var haltDeadline: Int?
    private var stopDeadline: Int?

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

    private func setPseudoUser(_ user: PseudoUser) {
        pseudoUser = user
        xserver.pseudoUser = user
    }

    private var nlsDirectory: String { loader.defaults.paths.dataTop + "/lib/nls/msg" }

    private func message(_ number: Int, _ text: String, _ args: [String] = []) -> String {
        MessageFormat.format(logger.messages.message(set: 4, number: number, default: text), args)
    }

    // MARK: CloseOnFork

    public func registerCloseOnFork(_ fd: Int32) { closeMask.insert(fd) }

    public func closeOnFork() {
        for fd in closeMask { close(fd) }
        closeMask.removeAll()
    }

    // MARK: Xservers

    private static let acceptableTypes = [
        DisplayType(location: .local, lifetime: .permanent, origin: .fromFile),
        DisplayType(location: .foreign, lifetime: .permanent, origin: .fromFile),
    ]

    /// ScanServers: false, ако файлът не може да се отвори.
    @discardableResult
    public func scanServers() -> Bool {
        guard let servers = config.servers else {
            logger.error(message(19, "Can not access servers file %1$s\n", [""]))
            return false
        }
        if servers.hasPrefix("/") {
            guard let bytes = readFileBytes(servers) else {
                logger.error(message(0, "Can not access servers file %1$s\n", [servers]))
                return false
            }
            if serversModTime == 0 {
                var st = stat()
                if stat(servers, &st) == 0 { serversModTime = Int(st.st_mtim.tv_sec) }
            }
            let text = String(decoding: bytes, as: UTF8.self)
            for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                parseDisplay(String(line))
            }
        } else {
            parseDisplay(servers)
        }
        return true
    }

    /// ParseDisplay (file.c): разбира ред и създава/обновява дисплей.
    @discardableResult
    func parseDisplay(_ source: String) -> Bool {
        let words = XserversParser.splitIntoWords(source)
        if words.isEmpty { return false }
        if words.count < 2 {
            logger.error(message(20, "Missing display type for %1$s\n", [words[0]]))
            return false
        }

        let hostname: () -> String = { [unowned self] in
            let h = XserversParser.currentHostname()
            if self.addressResolver.ipv4Address(ofHost: h) == nil {
                self.logger.error(self.message(21, "Hostname %1$s is invalid. Setting DISPLAY to ':0'\n", [h]))
                return ""
            }
            return h
        }
        guard let entry = XserversParser.parse(line: source, hostname: hostname) else { return false }

        if entry.typeName == "local_uid" {
            logger.debug("Xservers 'local_uid' pseudo user = \(entry.pseudoUser ?? "")\n")
            if let name = entry.pseudoUser, let p = users.passwd(named: name) {
                setPseudoUser(PseudoUser(uid: p.uid, gid: p.gid))
            } else {
                logger.debug("Could not get password entry for user name '\(entry.pseudoUser ?? "")'\n")
            }
        }

        if !DisplayManager.acceptableTypes.contains(entry.type) {
            logger.error(message(22, "Unacceptable display type %1$s for display %2$s\n",
                                 [entry.typeName, entry.name]))
        }

        let d: ManagedDisplay
        if let existing = displays.find(name: entry.name) {
            d = existing
            d.state = .oldEntry
            if let cls = entry.displayClass, cls != d.displayClass { d.displayClass = cls }
            logger.debug("Found existing display:  \(d.name) \(d.displayClass ?? "") \(entry.typeName)")
        } else {
            guard let created = displays.new(name: entry.name, displayClass: entry.displayClass) else { return false }
            d = created
            logger.debug("Found new display:  \(d.name) \(d.displayClass ?? "") \(entry.typeName)")
        }
        d.displayType = entry.type
        d.argv = entry.argv
        logger.debug(entry.argv.map { " " + $0 }.joined() + "\n")

        if let g = entry.gettyLine, !g.isEmpty { d.gettyLine = g }
        if d.gettyLine == "None" || d.gettyLine == "none" { d.gettyLine = "??" }
        return true
    }

    // MARK: файлове и време

    private func mtime(_ path: String?) -> Int? {
        guard let path = path, !path.isEmpty else { return nil }
        var st = stat()
        return stat(path, &st) == 0 ? Int(st.st_mtim.tv_sec) : nil
    }

    private func setConfigFileTime() { if let t = mtime(config.configFile) { configModTime = t } }
    private func setAccessFileTime() { if let t = mtime(config.accessFile) { accessFileModTime = t } }

    /// MakeLangList
    private func makeLangList() {
        let list = LanguageList.make(nlsDir: nlsDirectory, timeout: config.langListTimeout) { [unowned self] in
            self.logger.error(self.message(60,
                "Scan of %1$s directory exceeded %2$d seconds. Terminating scan...\n",
                [self.nlsDirectory, String(self.config.langListTimeout)]))
        }
        languageList = list.joined(separator: " ") + " "
    }

    public func rescanServers() {
        logger.debug("Rescanning servers\n")
        logger.info(message(0, "Rebuilding default language list from %1$s\n", [nlsDirectory]))
        makeLangList()
        logger.info(message(0, "Rescanning both config and servers files\n"))
        displays.forEach { $0.state = .missingEntry }                   // MarkDisplay
        displays.forEach { d in                                         // KillDisplay
            logger.debug("Sending HUP to display \(d.name)\n")
            if d.pid > 0 { killProcess(pid_t(d.pid), SIGHUP) }          // НЕ kill(-1, ...): виж бележката
        }
        loader.reinit()
        loader.loadDMResources()
        applyConfig()
        scanServers()
        setAccessFileTime()
        access.scan()
        startDisplays()
    }

    /// RescanIfMod
    public func rescanIfMod() {
        if let t = mtime(config.configFile), t != configModTime {
            logger.debug("Config file \(config.configFile ?? "") has changed, rereading\n")
            logger.info(message(0, "Rereading configuration file %1$s\n", [config.configFile ?? ""]))
            configModTime = t
            loader.reinit()
            loader.loadDMResources()
            applyConfig()
        }
        if let servers = config.servers, servers.hasPrefix("/"), let t = mtime(servers), t != serversModTime {
            logger.debug("Servers file \(servers) has changed, rescanning\n")
            logger.info(message(0, "Rereading servers file %1$s\n", [servers]))
            serversModTime = t
            displays.forEach { $0.state = .missingEntry }
            scanServers()
        }
        if let file = config.accessFile, !file.isEmpty, let t = mtime(file), t != accessFileModTime {
            logger.debug("Access file \(file) has changed, rereading\n")
            logger.info(message(0, "Rereading access file %1$s\n", [file]))
            accessFileModTime = t
            access.scan()
        }
    }

    // MARK: чакане

    /// Едно завъртане на главния цикъл: сигнали, умрели деца, нови екрани, сокети.
    func step() {
        if SignalPipe.takeTerminate() != nil { stopAll() }
        if SignalPipe.takeHangup() && !isStopping { rescanServers() }
        if SignalPipe.takeChild() {
            while let dead = reap() { processChildDeath(pid: dead.pid, status: dead.status) }
            // Спирачка: екран, който умира веднага, не бива да върти цикъла.
            if !isStopping { sleepSeconds(1) }
        }
        if let deadline = stopDeadline, now() >= deadline {
            stopDeadline = nil
            displays.forEach { d in
                if d.pid > 0 { killProcess(pid_t(d.pid), SIGKILL) }
                if d.serverPid > 0 { killProcess(pid_t(d.serverPid), SIGKILL) }
            }
        }
        if let deadline = haltDeadline, now() >= deadline { haltDeadline = nil }
        startDisplays()
        logger.trimErrorFile()
        guard sockets.anyWellKnownSockets || displays.anyDisplaysLeft else { return }

        let deadline = [haltDeadline, stopDeadline].compactMap { $0 }.min()
        let ready = sockets.pollReadable(timeout: deadline.map { Double(max(1, $0 - now())) },
                                         wakeFd: SignalPipe.readFd)
        SignalPipe.drain()
        if ready.xdmcp { xdmcp?.processRequestSocket() }
        if ready.chooser { chooserService.processChooserSocket(listenFd: sockets.chooserFd) }
    }

    private func reap() -> (pid: pid_t, status: Int32)? {
        var status: Int32 = 0
        let pid = waitpid(-1, &status, WNOHANG)
        return pid > 0 ? (pid, status) : nil
    }

    /// StopAll
    func stopAll() {
        guard !isStopping else { return }
        logger.debug("Shutting down entire manager\n")
        sockets.destroyWellKnownSockets()
        isStopping = true
        stopDeadline = now() + 15
        displays.forEach { stopDisplay($0) }
    }

    /// ProcessChildDeath
    func processChildDeath(pid: pid_t, status: Int32) {
        let result = ProcessResult(status: status)
        logger.debug("Process \(pid) ended: \(result)\n")
        if config.autoRescan && !isStopping { rescanIfMod() }

        if let d = displays.find(pid: Int(pid)) {
            d.pid = -1
            if d.status != .zombie {
                processDisplayExit(d, result)
            } else if d.serverPid <= 0 {
                displays.remove(d)
            }
        } else if let d = displays.find(serverPid: Int(pid)) {
            d.serverPid = -1
            switch d.status {
            case .zombie:
                // Процесът за дисплея още затваря сесията: чакаме и него.
                logger.debug("Zombie server reaped\n")
                if d.pid <= 0 { displays.remove(d) }
            case .phoenix, .suspended:
                logger.debug("Server ended, restarting display \(d.name)\n")
                d.status = .notRunning
            case .running:
                logger.error("Server for display \(d.name) terminated unexpectedly: \(result)\n")
                if d.pid != -1 { terminateProcess(pid_t(d.pid), SIGTERM) }
            case .notRunning:
                break
            }
        }
    }

    private func processDisplayExit(_ d: ManagedDisplay, _ result: ProcessResult) {
        let isLocal = d.displayType.location == .local
        let fromXDMCP = d.displayType.origin == .fromXDMCP
        // Процесът на дисплея, убит със сигнал, не е оставил чист сървър.
        let code = result.exitCode ?? (isStopping ? DisplayExit.obeySession : DisplayExit.reserver)

        switch code {
        case DisplayExit.obeySession, DisplayExit.reserver: d.startTries = 0
        case DisplayExit.openFailed: break
        default: if !isLocal { d.startTries = 0 }
        }

        switch code {
        case DisplayExit.shutdown, DisplayExit.reboot:
            if isLocal && d.resources.allowShutdown { halt(reboot: code == DisplayExit.reboot) }
            restartDisplay(d, forceReserver: false)
        case DisplayExit.unmanage:
            stopDisplay(d)
        case DisplayExit.obeySession:
            if d.displayType.lifetime != .permanent || d.status == .zombie { stopDisplay(d) }
            else { restartDisplay(d, forceReserver: false) }
        case DisplayExit.openFailed:
            if fromXDMCP { xdmcp?.sendFailed(d, reason: "Cannot open display") }
            if !isLocal { d.startTries += 1 }
            if fromXDMCP || d.status == .zombie || d.startTries >= d.resources.startAttempts { stopDisplay(d) }
            else { restartDisplay(d, forceReserver: true) }
        case DisplayExit.reserver, DisplayExit.remanage:
            if fromXDMCP || d.status == .zombie { stopDisplay(d) }
            else { restartDisplay(d, forceReserver: code == DisplayExit.reserver) }
        case DisplayExit.suspend:
            if isLocal { stopDisplay(d) } else { restartDisplay(d, forceReserver: false) }
        default:
            logger.error("Unknown session exit code \(code) for display \(d.name)\n")
            stopDisplay(d)
        }
    }

    /// Спира или рестартира машината. Ако командата пропадне, екранът за вход
    /// се връща веднага, а иначе след минута (отменено спиране).
    private func halt(reboot: Bool) {
        guard let command = reboot ? config.rebootCommand : config.shutdownCommand else { return }
        let argv = ProcessEnvironment.parseArgs([], command)
        guard !argv.isEmpty else { return }
        logger.info("Running \(command) as requested on the login screen\n")
        if runCommand(argv) == 0 {
            haltDeadline = now() + 60
        } else {
            logger.error("\(command) failed\n")
        }
    }

    // MARK: дисплеи

    /// CheckDisplayStatus за всички дисплеи
    func startDisplays() {
        guard haltDeadline == nil else { return }
        displays.forEach { d in
            guard d.displayType.origin == .fromFile else { return }
            if d.state == .missingEntry {
                // Редът е махнат от Xservers: спира се окончателно.
                if d.status != .zombie { stopDisplay(d, forever: true) }
                return
            }
            d.state = .oldEntry
            if d.status == .notRunning { launchDisplay(d) }
        }
    }

    private func setAuthFile(_ d: ManagedDisplay, _ path: String?) {
        var r = d.resources
        r.authFile = path
        d.resources = r
    }

    /// XdmcpHost
    public func startDisplay(_ d: ManagedDisplay) { launchDisplay(d) }

    /// StartDisplay: сървър (ако е локален) и процес за дисплея.
    @discardableResult
    func launchDisplay(_ d: ManagedDisplay) -> Bool {
        logger.debug("StartDisplay(): \(d.name)\n")
        if d.displayType.origin == .fromFile && isStopping {
            displays.remove(d)
            return false
        }

        // Презареждането на ресурсите губи пътя на създадения от нас файл.
        let previous = d.resources.authFile
        d.resources = loader.loadDisplayResources(displayName: d.name, displayClass: d.displayClass,
                                                  current: d.resources)
        if d.resources.authFile == nil, let previous, let dir = config.authDir, previous.hasPrefix(dir) {
            setAuthFile(d, previous)
        }

        if d.displayType.location == .local {
            var r = d.resources
            r.pingInterval = 0
            d.resources = r

            if r.authorize {
                authorization.setLocalAuthorization(d)
                if d.serverPid > 0 && r.resetForAuth && r.resetSignal != 0 {
                    killProcess(pid_t(d.serverPid), Int32(r.resetSignal))
                }
            }
            if d.gettyLine?.isEmpty ?? true { d.gettyLine = "??" }

            if d.serverPid == -1 {
                let tries = d.startTries
                d.startTries += 1
                if tries >= r.startAttempts || !startServer(d) {
                    logger.error("Server for display \(d.name) can't be started.\n")
                    d.serverPid = -1
                    displays.remove(d)
                    return false
                }
            }
        } else if !d.authorizations.isEmpty {
            _ = authorization.saveServerAuthorizations(d, auths: d.authorizations)
        }
        logger.syncErrorFile()

        let pid = forkProcess()
        if pid == 0 { runDisplayChild(d) }
        if pid < 0 {
            logger.error("Cannot create a process for display \(d.name)\n")
            sleepSeconds(1)
            return false
        }
        logger.debug("Child manager process started for \(d.name). pid = \(pid)\n")
        d.pid = Int(pid)
        d.status = .running
        return true
    }

    /// Името на дисплея за Debug() в детето: без ".екран".
    static func childDisplayName(_ name: String) -> String {
        guard let colon = name.firstIndex(of: ":"), let dot = name[colon...].firstIndex(of: ".") else { return name }
        return String(name[..<dot])
    }

    /// Процесът на дисплея: чака сървъра и води екрана и сесията.
    private func runDisplayChild(_ d: ManagedDisplay) -> Never {
        ChildProcess.cleanUp(closeOnFork: closeOnFork)
        SignalPipe.install([SIGTERM, SIGHUP, SIGCHLD])
        SignalPipe.ignore(SIGPIPE)
        logger.displayName = Self.childDisplayName(d.name)

        authorization.setAuthorization(d, xSetAuthorization: setXAuthorization)
        guard xserver.waitForServer(d) else { _exit(DisplayExit.openFailed) }
        let runner = makeRunner(self)
        _exit(d.useChooser ? runner.runChooser(d) : runner.manageSession(d))
    }

    /// TerminateProcess: сигнал и SIGCONT (в случай че е спрян)
    func terminateProcess(_ pid: pid_t, _ sig: Int32) {
        killProcess(pid, sig)
        killProcess(pid, SIGCONT)
    }

    /// StopDisplay
    public func stopDisplay(_ d: ManagedDisplay) { stopDisplay(d, forever: isStopping) }

    /// Локален дисплей от Xservers се пуска отново, щом сървърът му спре, освен
    /// при `forever`.
    func stopDisplay(_ d: ManagedDisplay, forever: Bool) {
        logger.debug("StopDisplay(): \(d.name), server pid = \(d.serverPid), manager pid = \(d.pid)\n")
        if d.pid > 0 { terminateProcess(pid_t(d.pid), SIGTERM) }
        if d.serverPid > 0 {
            d.status = d.displayType.location == .local && !forever ? .suspended : .zombie
            terminateProcess(pid_t(d.serverPid), Int32(d.resources.termSignal))
        } else if d.pid > 0 {
            d.status = .zombie
        } else {
            displays.remove(d)
        }
    }

    /// RestartDisplay
    func restartDisplay(_ d: ManagedDisplay, forceReserver: Bool) {
        if d.serverPid > 0 && (forceReserver || d.resources.terminateServer) {
            terminateProcess(pid_t(d.serverPid), Int32(d.resources.termSignal))
            d.status = .phoenix
        } else {
            d.status = .notRunning
        }
    }

    // MARK: pid файл

    /// StorePid: 0 при успех, -1 при грешка, >0 pid на работещ друг dtlogin.
    public func storePid() -> Int {
        guard let path = config.pidFile, !path.isEmpty else { return 0 }

        pidFd = open(path, O_RDWR)
        if pidFd == -1 && errno == ENOENT {
            let created = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
            if created != -1 { close(created) }
            pidFd = open(path, O_RDWR)
        }
        if pidFd == -1 {
            logger.error("Process ID file \(path) cannot be opened\n")
            return -1
        }

        var oldPid = -1
        if let bytes = readAllFromStart(pidFd) {
            let digits = String(decoding: bytes, as: UTF8.self)
            let parsed = ResourceValue.cInt(digits)
            let hasNumber = digits.drop(while: { $0 == " " || $0 == "\n" || $0 == "\t" })
                .first.map { $0.isNumber || $0 == "-" || $0 == "+" } ?? false
            oldPid = hasNumber ? parsed : -1
        }
        lseek(pidFd, 0, SEEK_SET)

        if config.lockPidFile {
            if lockf(pidFd, F_TLOCK, 0) == -1 {
                return (errno == EAGAIN || errno == EACCES) ? oldPid : -1
            }
        }
        let truncated = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)       // creat(pidFile, 0644)
        if truncated != -1 { close(truncated) }
        writeAll(fd: pidFd, "\(getpid())\n")
        registerCloseOnFork(pidFd)
        return 0
    }

    private func readAllFromStart(_ fd: Int32) -> [UInt8]? {
        lseek(fd, 0, SEEK_SET)
        return readAll(fd: fd)
    }

    public func unlockPidFile() {
        if config.lockPidFile { _ = lockf(pidFd, F_ULOCK, 0) }
        close(pidFd)
    }

    // MARK: директории

    /// dtMakeDefaultDir
    public func makeDefaultDirectories() {
        let top = loader.defaults.paths.logfilesTop
        mkdirIfNeeded("/var", 0o755, force: false)
        mkdirIfNeeded(top, 0o755, force: true)
        mkdirIfNeeded(top + "/tmp", 0o755, force: true)
        mkdirIfNeeded(top + "/appconfig", 0o755, force: true)
        mkdirIfNeeded(top + "/appconfig/appmanager", 0o755, force: true)
    }

    func mkdirIfNeeded(_ dir: String, _ mode: mode_t, force: Bool) {
        var st = stat()
        if stat(dir, &st) != 0 {
            if mkdir(dir, mode) == 0 {
                chmod(dir, mode)                         // umask не е нула
                logger.debug("Created dir \(dir)\n")
            } else {
                logger.error("Unable to create dir \(dir)\n")
            }
        } else if force && (st.st_mode & mode) != mode {
            if chmod(dir, st.st_mode | mode) == 0 {
                logger.debug("Set permissions on \(dir)\n")
            } else {
                logger.error("Unable to set permissions on \(dir)\n")
            }
        }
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
