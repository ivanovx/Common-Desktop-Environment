// Порт на dtlogin/session.c: ManageSession, RunGreeter, StartClient, AbortClient,
// SetupDisplay, RunChooser, SessionExit.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// РАЗЛИКИ ОТ C (умишлени):
//  - няма siglongjmp: всяко чакане гледа и SignalPipe, а функциите връщат код
//  - екранът за вход не е root, а потребител без права, с копие на ключа за X
//  - PAM води разговора направо с екрана (LoginAuthenticator.swift); изтеклата
//    парола се сменя там, а не с /bin/passwd в xterm
//  - дали входът е успешен решава само този процес; от екрана идва само изборът
//    на сесия
//  - преди смяната на правата се проверява, че тя е станала
//  - процесите на сесията се спират като група (TERM, после KILL)
// Махнати: BLS, BYPASSLOGIN, AFS, secure RPC ключовете и SIA.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Каквото процесът за дисплея прави направо с X сървъра.
public protocol DisplayDecorator {
    /// Черен фон и курсор-часовник, докато се появи екранът.
    func showBusy()
}

public final class SessionController: SessionRunner {
    private let loader: ResourceLoader
    private let logger: Logger
    private let xserver: XServerManager
    private let access: AccessControl
    private let languageList: String
    private let chooserAddress: () -> NetAddress?

    public var users: UserDatabase = SystemUserDatabase()
    public var groups: GroupDatabase = SystemGroupDatabase()
    /// nil: според ресурса pamService.
    public lazy var authenticator: LoginAuthenticator = {
        if let service = config.pamService { return PamLoginAuthenticator(service: service, logger: logger) }
        return ShadowLoginAuthenticator(authenticator: ShadowAuthenticator(logger: logger), logger: logger)
    }()
    /// Секунди между SIGTERM и SIGKILL към сесията.
    var killDelay: Double = 5
    /// Пауза след екран, който не може да тръгне.
    var failureDelay: Double = 5
    /// Единицата на pingInterval е минута.
    var pingUnit: Double = 60
    /// Чуждите процеси вървят от името на съответния потребител.
    var dropsPrivileges = geteuid() == 0

    private var config: DmConfig { loader.config }

    public init(loader: ResourceLoader, xserver: XServerManager, access: AccessControl,
                languageList: String, chooserAddress: @escaping () -> NetAddress? = { nil },
                logger: Logger = .shared) {
        self.loader = loader
        self.xserver = xserver
        self.access = access
        self.languageList = languageList
        self.chooserAddress = chooserAddress
        self.logger = logger
    }

    public convenience init(manager: DisplayManager) {
        let sockets = manager.sockets
        self.init(loader: manager.loader, xserver: manager.xserver, access: manager.access,
                  languageList: manager.languageList, chooserAddress: { sockets.chooserAddress() },
                  logger: manager.logger)
    }

    // MARK: помощни

    private var greeterDirectory: String { (config.authDir ?? loader.defaults.authDir) + "/greeter" }

    /// Потребителят на екрана; nil, ако процесът не е root (проба) или няма такъв.
    private func greeterIdentity() -> ProcessIdentity? {
        guard dropsPrivileges else { return nil }
        for name in [config.greeterUser, "dtgreet", "_dtgreet", "nobody"].compactMap({ $0 }) {
            if let entry = users.passwd(named: name), entry.uid != 0 { return ProcessIdentity(entry) }
        }
        return nil
    }

    private func location(_ d: ManagedDisplay) -> String {
        d.displayType.location == .local ? "local" : "remote"
    }

    /// Средата на скриптовете и на екрана: systemEnv и добавеното от SetupDisplay.
    private func systemEnvironment(_ verifier: Verifier, _ d: ManagedDisplay) -> ProcessEnvironment {
        var env = verifier.systemEnv(d, user: nil, home: nil)
        if let auth = d.resources.authFile { env.set("XAUTHORITY", auth) }
        env.set(GreeterVariable.location, location(d))
        return env
    }

    /// pingInterval в секунди; nil за локален дисплей.
    private func pingSeconds(_ d: ManagedDisplay) -> Double? {
        let minutes = d.resources.pingInterval
        return d.displayType.location == .local || minutes <= 0 ? nil : Double(minutes) * pingUnit
    }

    private enum Waited { case exited(ProcessResult), interrupted(Interruption), timedOut }

    /// Чака процес; ако е даден `display`, проверява и отдалечения му X сървър.
    private func waitFor(_ pid: pid_t, display: ManagedDisplay? = nil, seconds: Double? = nil) -> Waited {
        let deadline = seconds.map { monotonicSeconds() + $0 }
        let interval = display.flatMap(pingSeconds)
        var nextPing = interval.map { monotonicSeconds() + $0 }
        while true {
            var status: Int32 = 0
            let result = waitpid(pid, &status, WNOHANG)
            if result == pid { return .exited(ProcessResult(status: status)) }
            if result < 0 && errno != EINTR { return .exited(ProcessResult(status: 0)) }
            if SignalPipe.takeTerminate() != nil { return .interrupted(.terminated) }
            if let deadline, monotonicSeconds() >= deadline { return .timedOut }
            if let due = nextPing, let interval, let display, monotonicSeconds() >= due {
                guard xserver.pingServer(display) else { return .interrupted(.displayLost) }
                nextPing = monotonicSeconds() + interval
            }
            let next = [deadline, nextPing].compactMap { $0 }.min()
            SignalPipe.wait(seconds: next.map { max(0, $0 - monotonicSeconds()) })
        }
    }

    /// AbortClient: спира цялата група процеси и прибира водача ѝ.
    private func stopGroup(_ pid: pid_t) {
        kill(-pid, SIGTERM)
        kill(-pid, SIGCONT)
        if case .exited = waitFor(pid, seconds: killDelay) {
            kill(-pid, SIGKILL)
        } else {
            kill(-pid, SIGKILL)
            waitForExit(pid)
        }
    }

    /// Пуска скрипт на администратора (Xsetup, Xstartup, Xreset). nil, ако няма такъв.
    private func runScript(_ command: String?, arguments: [String] = [],
                           environment: ProcessEnvironment) -> ProcessResult? {
        guard let command, !command.isEmpty else { return nil }
        return ProcessLauncher(argv: ProcessEnvironment.parseArgs([], command) + arguments,
                               environment: environment).run(logger: logger)
    }

    /// Изчаква след провал, за да не се върти цикълът; връща `code`.
    private func pause(then code: Int32) -> Int32 {
        let deadline = monotonicSeconds() + failureDelay
        while monotonicSeconds() < deadline {
            if SignalPipe.takeTerminate() != nil { return DisplayExit.unmanage }
            SignalPipe.wait(seconds: deadline - monotonicSeconds())
        }
        return code
    }

    /// Подготвя ключа за X на процес от името на `identity` и вика `body` с пътя му
    /// (nil = без ключ). Копието се трие след това. nil при грешка.
    private func withAuthority<T>(_ d: ManagedDisplay, for identity: ProcessIdentity?,
                                  _ body: (String?) -> T) -> T? {
        if identity == nil && dropsPrivileges {
            logger.error("There is no unprivileged user for the login screen (resource greeterUser)\n")
            return nil
        }
        guard let source = d.resources.authFile, let identity else { return body(d.resources.authFile) }
        let store = BackgroundStore(directory: greeterDirectory, logger: logger)
        let name = cleanUpName(d.name, maxLength: 128).filter { $0 != "/" } + ".auth"
        guard let bytes = readFileBytes(source), store.prepare(),
              store.write(bytes, as: name, owner: identity) else {
            logger.error("Cannot give the login screen access to display \(d.name)\n")
            return nil
        }
        let path = greeterDirectory + "/" + name
        defer { unlink(path) }
        return body(path)
    }

    // MARK: ManageSession

    public func manageSession(_ d: ManagedDisplay) -> Int32 {
        logger.debug("ManageSession(): \(d.name)\n")
        while true {
            (xserver.connection as? DisplayDecorator)?.showBusy()
            let resources = SessionResources.load(display: d, paths: loader.defaults.paths, logger: logger)
            let verifier = Verifier(config: config, languageList: languageList,
                                    resourceDB: resources.database, users: users, groups: groups, logger: logger)
            let environment = systemEnvironment(verifier, d)
            _ = runScript(d.resources.setup, environment: environment)
            if let server = xserver.connection as? FontPathServer {
                FontPath.apply(display: d, server: server, headResource: config.fontPathHead,
                               tailResource: config.fontPathTail, sysParmsFile: config.sysParmsFile, logger: logger)
            }
            if SignalPipe.takeTerminate() != nil { return DisplayExit.unmanage }

            let identity = greeterIdentity()
            let result = withAuthority(d, for: identity) { authority in
                runGreeter(d, identity, greeterEnvironment(d, resources, environment, authority: authority))
            }
            switch result {
            case nil: return pause(then: DisplayExit.remanage)
            case .reload?: continue
            case .exit(let code)?: return code
            case .login(let login)?: return runSession(d, login, verifier)
            }
        }
    }

    // MARK: екранът за вход

    private struct Login {
        var session: LoginSession
        var entry: PasswdEntry
        /// Средата от PAM модулите
        var environment: [String]
        /// Notify кодът на избраната сесия
        var choice = Notify.ok
    }

    private enum GreeterResult { case login(Login), exit(Int32), reload }

    func greeterEnvironment(_ d: ManagedDisplay, _ resources: SessionResources, _ base: ProcessEnvironment,
                            authority: String?) -> ProcessEnvironment {
        let r = d.resources
        var env = base
        func flag(_ name: String, _ value: Bool) { env.set(name, value ? "True" : "False") }
        if let authority { env.set("XAUTHORITY", authority) }
        env.set("HOME", "/")
        flag(GreeterVariable.grabServer, r.grabServer)
        env.set(GreeterVariable.grabTimeout, String(r.grabTimeout))
        if !d.language.isEmpty { env.set("LANG", d.language) }
        let list = r.langList ?? ""
        env.set(GreeterVariable.languageList, list.isEmpty ? languageList : list)
        if let greeting = resources.greeting(displayName: d.name) { env.set(GreeterVariable.greeting, greeting) }
        env.set(GreeterVariable.sessions, SessionChoice.encode(resources.choices))
        // Отдалечен терминал не вижда потребителите и не може да спре машината.
        let isLocal = d.displayType.location == .local
        flag(GreeterVariable.showUsers, r.showUsers && isLocal)
        flag(GreeterVariable.allowShutdown, r.allowShutdown && isLocal)
        flag(GreeterVariable.showLanguage, r.showLanguage)
        env.set(GreeterVariable.background, greeterDirectory)
        if let screen = resources.database.get(name: "Dtlogin.xineramaPreferredScreen",
                                               class: "Dtlogin.XineramaPreferredScreen") {
            env.set(GreeterVariable.preferredScreen, screen)
        }
        return env
    }

    private func runGreeter(_ d: ManagedDisplay, _ identity: ProcessIdentity?,
                            _ environment: ProcessEnvironment) -> GreeterResult {
        let started = monotonicSeconds()
        guard let program = d.resources.greeter, let greeter = GreeterChannel(
            argv: ProcessEnvironment.parseArgs([], program), environment: environment, identity: identity,
            checkInterval: pingSeconds(d), check: { [xserver] in xserver.pingServer(d) }, logger: logger)
        else { return .exit(pause(then: DisplayExit.remanage)) }

        var login: Login?
        while login == nil, let response = try? greeter.askLogin() {
            switch response {
            case .language(let language): d.language = language
            case .challenge(let name) where !name.isEmpty: login = attempt(d, name, greeter)
            default: break
            }
        }
        if login != nil { _ = try? greeter.exchange(.exit) }

        // Оттук екранът трябва да излезе сам.
        var ending = greeter.interruption
        if ending == nil || ending == .closed {
            switch waitFor(greeter.pid, seconds: 10) {
            case .interrupted(let reason): ending = reason
            case .timedOut: ending = .terminated
            case .exited(let result):
                logger.debug("Login screen of \(d.name) ended: \(result)\n")
                if var accepted = login {
                    if let code = result.exitCode.map(Int.init), Self.isSession(code) {
                        accepted.choice = code
                        return .login(accepted)
                    }
                    accepted.session.close()
                }
                return greeterEnded(d, result, lasted: monotonicSeconds() - started)
            }
        }
        stopGroup(greeter.pid)
        login?.session.close()
        switch ending {
        case .hangup: return .reload
        case .displayLost: return .exit(displayLost(d))
        default: return .exit(DisplayExit.unmanage)
        }
    }

    static func isSession(_ code: Int) -> Bool {
        [Notify.ok, Notify.failsafe, Notify.dtlite, Notify.dt, Notify.xdm, Notify.lastDt].contains(code)
            || code > Notify.altDts
    }

    /// Екранът е излязъл без вход.
    private func greeterEnded(_ d: ManagedDisplay, _ result: ProcessResult, lasted: Double) -> GreeterResult {
        switch result.exitCode.map(Int.init) {
        case Notify.abort: return .exit(DisplayExit.openFailed)
        case Notify.restart: return .exit(DisplayExit.reserver)
        case Notify.abortDisplay: return .exit(DisplayExit.unmanage)
        case Notify.noWindows: return .exit(DisplayExit.suspend)
        case Notify.langChange: return .reload
        case Notify.shutdown: return .exit(DisplayExit.shutdown)
        case Notify.reboot: return .exit(DisplayExit.reboot)
        default:
            logger.error("The login screen of display \(d.name) ended: \(result)\n")
            return .exit(lasted < 10 ? pause(then: DisplayExit.remanage) : DisplayExit.remanage)
        }
    }

    /// Един опит за вход. nil: питай отначало.
    private func attempt(_ d: ManagedDisplay, _ name: String, _ greeter: GreeterChannel) -> Login? {
        switch authenticator.login(display: d, name: name, prompter: greeter) {
        case .cancelled: return nil
        case .failure(let text):
            logger.info("Login failed on display \(d.name)\n")
            greeter.show(text)
            return nil
        case .success(let session):
            let variables = ["XDG_SESSION_TYPE=x11", "XDG_SESSION_CLASS=user", "XDG_SESSION_DESKTOP=CDE",
                             "XDG_CURRENT_DESKTOP=CDE", "DISPLAY=\(d.name)"]
            guard greeter.interruption == nil, let entry = users.passwd(named: session.userName),
                  let environment = session.open(identity: ProcessIdentity(entry), environment: variables) else {
                session.close()
                greeter.show("The session could not be opened; please see your system administrator.")
                return nil
            }
            return Login(session: session, entry: entry, environment: environment)
        }
    }

    // MARK: сесията

    /// userEnviron, допълнена от PAM модулите.
    private func sessionEnvironment(_ d: ManagedDisplay, _ login: Login,
                                    _ base: ProcessEnvironment) -> ProcessEnvironment {
        var env = base
        // Езикът, избран на екрана, е по-важен от /etc/default/locale.
        let keepsLanguage = d.resources.showLanguage && !d.language.isEmpty
        for entry in login.environment {
            guard let eq = entry.firstIndex(of: "=") else { continue }
            let name = String(entry[..<eq])
            if name == "LANG" && keepsLanguage { continue }
            env.set(name, String(entry[entry.index(after: eq)...]))
        }
        env.set(GreeterVariable.location, location(d))
        return env
    }

    private func runSession(_ d: ManagedDisplay, _ login: Login, _ verifier: Verifier) -> Int32 {
        defer { login.session.close() }
        let user = login.entry.name
        var greet = GreetInfo(name: user)
        if login.choice == Notify.failsafe {
            greet.string = "failsafe"
        } else if login.choice != Notify.ok {
            d.sessionType = login.choice
        }
        guard let verified = verifier.verify(display: d, greet: greet) else {
            logger.error("There is no account information for \(user)\n")
            return DisplayExit.remanage
        }
        let userEnvironment = sessionEnvironment(d, login, verified.userEnviron)

        var system = verified.systemEnviron
        if let auth = d.resources.authFile { system.set("XAUTHORITY", auth) }
        system.set(GreeterVariable.location, location(d))
        if d.displayType.location == .local, let line = d.gettyLine { system.set("ITE", line) }
        system.set("USER_GID", String(login.entry.gid))
        system.set("ROOT_GID", String(users.passwd(named: "root")?.gid ?? 0))

        if let result = runScript(d.resources.startup, arguments: verified.argv, environment: system),
           result.exitCode != 0 {
            logger.error("The startup script refused the session of \(user): \(result)\n")
            return sessionExit(d, DisplayExit.obeySession)
        }
        captureBackground(d, login.entry, userEnvironment)

        guard let pid = startClient(d, verified.argv, userEnvironment, ProcessIdentity(login.entry),
                                    isFailsafe: login.choice == Notify.failsafe) else {
            return sessionExit(d, DisplayExit.remanage)
        }
        logger.debug("Session of \(user) started, pid \(pid)\n")

        var code = DisplayExit.obeySession
        switch waitFor(pid, display: d) {
        case .interrupted(let reason):
            stopGroup(pid)
            code = reason == .displayLost ? displayLost(d) : DisplayExit.unmanage
        case .exited(let result):
            logger.debug("Session of \(user) ended: \(result)\n")
            kill(-pid, SIGTERM)   // останалите от групата
        case .timedOut: break
        }

        captureBackground(d, login.entry, userEnvironment)
        _ = runScript(d.resources.reset, environment: system)
        return sessionExit(d, code)
    }

    private func captureBackground(_ d: ManagedDisplay, _ entry: PasswdEntry, _ environment: ProcessEnvironment) {
        guard let program = d.resources.greeter else { return }
        BackgroundStore(directory: greeterDirectory, logger: logger).capture(
            argv: ProcessEnvironment.parseArgs([], program) + [BackgroundStore.exportOption],
            environment: environment, user: dropsPrivileges ? ProcessIdentity(entry) : nil,
            owner: greeterIdentity())
    }

    /// SessionPingFailed
    private func displayLost(_ d: ManagedDisplay) -> Int32 {
        logger.debug("Display \(d.name) does not answer\n")
        return d.displayType.origin == .fromXDMCP ? DisplayExit.unmanage : DisplayExit.openFailed
    }

    /// SessionExit: от сесията не бива да остане нищо на локалния сървър.
    private func sessionExit(_ d: ManagedDisplay, _ code: Int32) -> Int32 {
        let r = d.resources
        guard !r.terminateServer, code != DisplayExit.openFailed else { return code }
        if d.serverPid >= 2 && r.resetSignal != 0 {
            kill(pid_t(d.serverPid), Int32(r.resetSignal))
        } else {
            xserver.resetServer(d)
        }
        return code
    }

    /// StartClient: процесът на потребителя.
    private func startClient(_ d: ManagedDisplay, _ command: [String], _ environment: ProcessEnvironment,
                             _ identity: ProcessIdentity, isFailsafe: Bool) -> pid_t? {
        let failsafe = ProcessEnvironment.parseArgs([], d.resources.failsafeClient ?? "") + ["-ls"]
        let argv = isFailsafe ? failsafe : command
        let pid = fork()
        if pid != 0 {
            if pid < 0 {
                logger.error("Cannot create a process for the session\n")
                return nil
            }
            setpgid(pid, pid)
            return pid
        }

        ChildProcess.cleanUp(closeOnFork: {})
        closeInheritedDescriptors()
        // Групите са наследени: зададе ги LoginSession.open().
        if dropsPrivileges && !identity.assume(withGroups: false) {
            logger.error("Cannot become user \(identity.user)\n")
            _exit(1)
        }
        var env = environment
        var home = env.get("HOME") ?? ""
        if home.isEmpty || chdir(home) != 0 {
            logger.error("No home directory \(home) for \(identity.user), using /\n")
            _ = chdir("/")
            home = "/"
            env.set("HOME", home)
        }
        if !isFailsafe {
            let fd = open(home + Verifier.lastSessionFile, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, 0o644)
            if fd >= 0 {
                writeAll(fd: fd, argv.joined(separator: " "))
                close(fd)
            }
        }
        if let path = UserAuthorization(logger: logger).set(display: d, context: UserAuthContext(
            home: home, userAuthDir: d.resources.userAuthDir, uid: identity.uid, gid: identity.gid)) {
            env.set("XAUTHORITY", path)
        }
        dup2(2, 1)
        executeProgram(argv, environment: env)
        logger.error("Session \(argv.first ?? "") cannot be executed: \(String(cString: strerror(errno)))\n")
        if !isFailsafe { executeProgram(failsafe, environment: env) }
        _exit(1)
    }

    // MARK: избор на хост

    public func runChooser(_ d: ManagedDisplay) -> Int32 {
        (xserver.connection as? DisplayDecorator)?.showBusy()
        let verifier = Verifier(config: config, languageList: languageList, users: users, groups: groups, logger: logger)
        let environment = systemEnvironment(verifier, d)
        _ = runScript(d.resources.setup, environment: environment)

        let identity = greeterIdentity()
        let code: Int32?? = withAuthority(d, for: identity) { authority in
            guard var command = ChooserLauncher.makeCommand(
                display: d, access: access, chooserAddress: chooserAddress(),
                systemEnvironment: environment, languageList: languageList, logger: logger) else { return nil }
            if let authority { command.environment.set("XAUTHORITY", authority) }
            command.environment.set("HOME", "/")
            command.environment.set(GreeterVariable.background, greeterDirectory)
            guard let pid = ProcessLauncher(argv: command.argv, environment: command.environment,
                                            identity: identity).start(logger: logger) else { return nil }
            guard case .interrupted = waitFor(pid, display: d) else { return DisplayExit.remanage }
            stopGroup(pid)
            return DisplayExit.unmanage
        }
        return (code ?? nil) ?? pause(then: DisplayExit.remanage)
    }
}
