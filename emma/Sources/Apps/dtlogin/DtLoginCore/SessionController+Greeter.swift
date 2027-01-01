#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

extension SessionController {
    // MARK: екранът за вход

    struct Login {
        var session: LoginSession
        var entry: PasswdEntry
        /// Средата от PAM модулите
        var environment: [String]
        /// Notify кодът на избраната сесия
        var choice = Notify.ok
    }

    enum GreeterResult { case login(Login), exit(Int32), reload }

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

    func runGreeter(_ d: ManagedDisplay, _ identity: ProcessIdentity?,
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
            let variables = ["XDG_SESSION_TYPE=x11", "XDG_SESSION_CLASS=user", "XDG_SESSION_DESKTOP=EDS",
                             "XDG_CURRENT_DESKTOP=EDS", "DISPLAY=\(d.name)"]
            guard greeter.interruption == nil, let entry = users.passwd(named: session.userName),
                  let environment = session.open(identity: ProcessIdentity(entry), environment: variables) else {
                session.close()
                greeter.show("The session could not be opened; please see your system administrator.")
                return nil
            }
            return Login(session: session, entry: entry, environment: environment)
        }
    }
}
