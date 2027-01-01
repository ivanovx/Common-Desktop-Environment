#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

extension DisplayManager {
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
}
