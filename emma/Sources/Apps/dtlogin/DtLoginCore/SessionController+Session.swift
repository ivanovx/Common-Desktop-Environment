import EDSSystemPaths
import CLogin
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

extension SessionController {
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
        if mayTurnOff(d) { env.set(MachinePower.loginVariable, "1") }
        return env
    }

    /// Както на екрана за вход: само пред самата машина.
    private func mayTurnOff(_ d: ManagedDisplay) -> Bool {
        d.resources.allowShutdown && d.displayType.location == .local
    }

    func runSession(_ d: ManagedDisplay, _ login: Login, _ verifier: Verifier) -> Int32 {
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
            // Restart и Shut Down от менюто на средата.
            if mayTurnOff(d), let power = result.exitCode.flatMap(MachinePower.init(sessionExitCode:)) {
                code = power == .shutDown ? DisplayExit.shutdown : DisplayExit.reboot
            }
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
    func displayLost(_ d: ManagedDisplay) -> Int32 {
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
        #if os(FreeBSD)
        let ownsSession = dropsPrivileges
        #else
        let ownsSession = false
        #endif
        let pid = fork()
        if pid != 0 {
            if pid < 0 {
                logger.error("Cannot create a process for the session\n")
                return nil
            }
            // Водач на група не може да започне сесия, а setsid() прави и група.
            if !ownsSession { setpgid(pid, pid) }
            return pid
        }

        if ownsSession && eds_start_login_session(identity.user) != 0 {
            logger.error("Cannot start a login session for \(identity.user)\n")
            _exit(1)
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
}
