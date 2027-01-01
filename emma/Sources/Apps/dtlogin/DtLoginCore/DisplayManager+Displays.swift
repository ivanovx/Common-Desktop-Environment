#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

extension DisplayManager {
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
}
