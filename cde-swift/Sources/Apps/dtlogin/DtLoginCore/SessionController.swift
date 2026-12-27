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
    let logger: Logger
    let xserver: XServerManager
    private let access: AccessControl
    let languageList: String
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

    var greeterDirectory: String { (config.authDir ?? loader.defaults.authDir) + "/greeter" }

    /// Потребителят на екрана; nil, ако процесът не е root (проба) или няма такъв.
    func greeterIdentity() -> ProcessIdentity? {
        guard dropsPrivileges else { return nil }
        for name in [config.greeterUser, "dtgreet", "_dtgreet", "nobody"].compactMap({ $0 }) {
            if let entry = users.passwd(named: name), entry.uid != 0 { return ProcessIdentity(entry) }
        }
        return nil
    }

    func location(_ d: ManagedDisplay) -> String {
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
    func pingSeconds(_ d: ManagedDisplay) -> Double? {
        let minutes = d.resources.pingInterval
        return d.displayType.location == .local || minutes <= 0 ? nil : Double(minutes) * pingUnit
    }

    enum Waited { case exited(ProcessResult), interrupted(Interruption), timedOut }

    /// Чака процес; ако е даден `display`, проверява и отдалечения му X сървър.
    func waitFor(_ pid: pid_t, display: ManagedDisplay? = nil, seconds: Double? = nil) -> Waited {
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
    func stopGroup(_ pid: pid_t) {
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
    func runScript(_ command: String?, arguments: [String] = [],
                           environment: ProcessEnvironment) -> ProcessResult? {
        guard let command, !command.isEmpty else { return nil }
        return ProcessLauncher(argv: ProcessEnvironment.parseArgs([], command) + arguments,
                               environment: environment).run(logger: logger)
    }

    /// Изчаква след провал, за да не се върти цикълът; връща `code`.
    func pause(then code: Int32) -> Int32 {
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
