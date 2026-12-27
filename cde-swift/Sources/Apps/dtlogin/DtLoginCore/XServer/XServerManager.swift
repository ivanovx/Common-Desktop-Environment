// Порт на dtlogin/reset.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import Dispatch

private var usr1Count: Int32 = 0

private func usr1Handler(_ sig: Int32) { usr1Count += 1 }   // CatchUsr1

private func systemSleep(_ seconds: Int) {
    if seconds > 0 { _ = sleep(UInt32(seconds)) }
}

public final class XServerManager {
    /// Отворената връзка (в C: статичният `dpy`).
    public var connection: XConnection?
    public private(set) var receivedUsr1 = 0

    public var pseudoUser: PseudoUser
    /// RegisterCloseOnFork (dm.c)
    public var registerCloseOnFork: (Int32) -> Void = { _ in }
    /// CloseOnFork (dm.c): вика се в детето преди exec
    public var closeOnFork: () -> Void = {}
    /// sleep(); подменя се в тестове
    public var sleepSeconds: (Int) -> Void = systemSleep
    /// alarm(pingTimeout * 60): единицата е минута. Подменя се в тестове.
    var pingTimeoutUnit: Double = 60

    private let connector: XConnector
    private let logger: Logger
    private let pingInFlight = Flag()

    public init(connector: XConnector, pseudoUser: PseudoUser, logger: Logger = .shared) {
        self.connector = connector
        self.pseudoUser = pseudoUser
        self.logger = logger
    }

    // MARK: старт

    /// StartServerOnce: стартира сървъра и чака SIGUSR1, смърт или изтичане на
    /// openDelay. true, ако сървърът е жив.
    public func startServerOnce(_ d: ManagedDisplay) -> Bool {
        logger.debug("Starting server for \(d.name)\n")
        receivedUsr1 = 0

        let res = d.resources
        var argv = d.argv
        if let authFile = res.authFile { argv += ["-auth", authFile] }
        guard !argv.isEmpty else {
            logger.error(logger.messages.message(set: 4, number: 28,
                                                 default: "StartServer(): no arguments\n"))
            return false
        }

        var env = ProcessEnvironment()
        if let s = res.environStr, !s.isEmpty { env.parse(s) }

        logger.debug("Server invoked as " + argv.map { "'\($0)' " }.joined() + "\n")

        // SIGUSR1 се блокира преди fork, за да не се изгуби; обработчикът
        // го брои, ако все пак стигне до друга нишка.
        _ = signal(SIGUSR1, usr1Handler)
        var usr1 = sigset_t()
        sigemptyset(&usr1)
        sigaddset(&usr1, SIGUSR1)
        var previous = sigset_t()
        sigprocmask(SIG_BLOCK, &usr1, &previous)
        defer { sigprocmask(SIG_SETMASK, &previous, nil) }

        let baseline = usr1Count
        let failure = Array(MessageFormat.format(
            logger.messages.message(set: 4, number: 29,
                                    default: "Server %1$s cannot be executed\n"),
            [argv[0]]).utf8)

        let pid = spawn(argv: argv, env: env.entries, failure: failure)
        if pid < 0 {
            logger.error(logger.messages.message(set: 4, number: 30,
                default: "StartServer() fork failed, sleeping\n"))
            return false
        }

        logger.debug("Server started. Process ID = \(pid)\n")
        d.serverPid = Int(pid)
        return !serverPause(seconds: res.openDelay, serverPid: pid, baseline: baseline)
    }

    /// StartServer: до serverAttempts опита (0 = без ограничение).
    public func startServer(_ d: ManagedDisplay) -> Bool {
        let attempts = d.resources.serverAttempts
        var ok = false
        var i = 0
        while attempts == 0 || i < attempts {
            ok = startServerOnce(d)
            if ok { break }
            sleepSeconds(d.resources.openDelay)
            i += 1
        }
        return ok
    }

    private func spawn(argv: [String], env: [String], failure: [UInt8]) -> pid_t {
        withCStrings(argv) { (cargv) -> pid_t in
            withCStrings(env) { (cenv) -> pid_t in
                let pid = fork()
                if pid == 0 {
                    ChildProcess.cleanUp(closeOnFork: closeOnFork)
                    _ = setgid(pseudoUser.gid)
                    _ = setuid(pseudoUser.uid)
                    _ = signal(SIGUSR1, SIG_IGN)   // сигнал към родителя, когато е готов
                    _ = execve(cargv[0]!, cargv, cenv)
                    failure.withUnsafeBufferPointer { _ = write(2, $0.baseAddress, $0.count) }
                    _exit(1)
                }
                return pid
            }
        }
    }

    /// serverPause: true, ако сървърът е умрял.
    private func serverPause(seconds: Int, serverPid: pid_t, baseline: Int32) -> Bool {
        logger.debug("Display Manager pausing until SIGUSR1 from server or timeout\n")

        var usr1 = sigset_t()
        sigemptyset(&usr1)
        sigaddset(&usr1, SIGUSR1)

        let deadline = monotonicSeconds() + Double(max(seconds, 0))
        var died = false

        while true {
            var slice = timespec(tv_sec: 0, tv_nsec: 20_000_000)
            if sigtimedwait(&usr1, nil, &slice) == SIGUSR1 { usr1Count += 1 }
            receivedUsr1 = Int(usr1Count - baseline)

            if usr1Count > baseline {
                logger.debug("Display Manager pause received SIGUSR1\n")
                break
            }

            var status: Int32 = 0
            let r = waitpid(serverPid, &status, WNOHANG)
            if r == serverPid || (r == -1 && errno == ECHILD) {
                logger.debug("Server dead\n")
                died = true
                break
            }

            if monotonicSeconds() >= deadline {
                logger.debug("Display Manager pause timed out\n")
                break
            }
        }

        if died {
            logger.debug("Server died\n")
            logger.error(logger.messages.message(set: 4, number: 31,
                                                 default: "Server unexpectedly died\n"))
        }
        return died
    }

    // MARK: връзка

    /// WaitForServer: отваря дисплея до openRepeat пъти. true при успех.
    public func waitForServer(_ d: ManagedDisplay) -> Bool {
        let res = d.resources
        let repeats = res.openRepeat > 0 ? res.openRepeat : 1
        let name = d.name

        attempts: for i in 0..<repeats {
            logger.debug("Before XOpenDisplay(\(name))\n")
            let connector = self.connector
            let outcome: TimedResult<XConnection?> = runWithTimeout(
                seconds: Double(res.openTimeout),
                onLateResult: { late in late?.close() }
            ) { connector.open(displayName: name) }

            switch outcome {
            case .completed(let conn):
                logger.debug("After XOpenDisplay()\n")
                if let conn = conn {
                    connection = conn
                    let fd = conn.connectionNumber
                    if d.displayType.location == .foreign { getRemoteAddress(d, fd: fd) }
                    registerCloseOnFork(fd)
                    _ = fcntl(fd, F_SETFD, 0)
                    return true
                }
                logger.debug("OpenDisplay failed\n")
                logger.debug("Waiting for server to start \(i)\n")
                sleepSeconds(res.openDelay)

            case .timedOut:
                logger.debug("Hung in open, aborting\n")
                if logOpenError(count: d.startTries) {
                    logger.error(MessageFormat.format(
                        logger.messages.message(set: 4, number: 32,
                            default: "Hung in XOpenDisplay(%1$s) attempt #%2$d, aborting.\n"),
                        [name, String(d.startTries)]))
                }
                break attempts
            }
        }

        logger.debug("Giving up on server\n")
        if logOpenError(count: d.startTries) {
            logger.error(MessageFormat.format(
                logger.messages.message(set: 4, number: 33,
                    default: "Server open attempt #%1$d failed for %2$s, giving up\n"),
                [String(d.startTries), name]))
        }
        return false
    }

    /// GetRemoteAddress
    func getRemoteAddress(_ d: ManagedDisplay, fd: Int32) {
        var storage = sockaddr_storage()
        var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
        let rc = withUnsafeMutablePointer(to: &storage) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { getpeername(fd, $0, &length) }
        }
        d.peer = nil
        if rc == 0, length > 0 {
            d.peer = withUnsafePointer(to: &storage) { p in
                p.withMemoryRebound(to: sockaddr.self, capacity: 1) { NetAddress(sockaddr: $0) }
            }
        }
        logger.debug("Got remote address \(d.name) \(d.peer == nil ? 0 : Int(length))\n")
    }

    // MARK: рестарт и проверка

    /// ResetServer: не за XDMCP дисплеи.
    public func resetServer(_ d: ManagedDisplay) {
        if let conn = connection, d.displayType.origin != .fromXDMCP {
            pseudoReset(conn, logger: logger)
        }
    }

    /// PingServer: true, ако сървърът е жив или само блокиран.
    /// Без връзка (нито `alternate`, нито отворена) връща false.
    public func pingServer(_ d: ManagedDisplay, alternate: XConnection? = nil) -> Bool {
        guard let conn = alternate ?? connection else { return false }

        // Предишната проверка още виси в Xlib: не пускаме втора върху същата връзка.
        if pingInFlight.testAndSet() {
            logger.debug("Server blocked, continuing...\n")
            return true
        }

        logger.debug("Ping server\n")
        let flag = pingInFlight
        let outcome: TimedResult<Bool> = runWithTimeout(
            seconds: Double(d.resources.pingTimeout) * pingTimeoutUnit
        ) {
            let alive = conn.noOpSync()
            flag.clear()
            return alive
        }

        switch outcome {
        case .completed(let alive):
            logger.debug(alive ? "Server alive\n" : "Server dead\n")
            return alive
        case .timedOut:
            logger.debug("Server blocked, continuing...\n")
            return true
        }
    }
}
