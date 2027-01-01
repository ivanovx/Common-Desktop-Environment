import EDSWork
import Foundation
import enum DtSvcCore.ShortCommand
#if canImport(Glibc)
import Glibc
#endif

extension SessionSupervisor {
    func enterBusy() -> Bool {
        exitLock.withLock {
            guard !busy, !isFinishing, !isStopping else { return false }
            busy = true
            return true
        }
    }

    func leaveBusy() { exitLock.withLock { busy = false } }

    /// A save while the session goes on (dtstyle, Save_Session): the
    /// directory, the pre-XSMP clients, then XSMP; the rest is
    /// `completeSave` when the XSMP clients are done.
    func saveSession(shutdown: Bool, saveType: Int32, interactStyle: Int32, fast: Bool,
                             homeSave: (startState: Int, confirmMode: Int)?) {
        guard enterBusy() else { return }
        defer { leaveBusy() }
        messaging?.announce("DtActivity_Beginning")
        beginSave(shutdown: shutdown, homeSave: homeSave)
        // With XSMP clients the end of their save completes it.
        guard let xsmpServer, xsmpServer.connectedClientCount > 0,
              xsmpServer.startSave(saveType: saveType, shutdown: shutdown, interactStyle: interactStyle, fast: fast) else {
            return completeSave(shutdown: shutdown)
        }
    }

    /// `SetupSaveState` and `NotifyProxyClients`.
    func beginSave(shutdown: Bool, homeSave: (startState: Int, confirmMode: Int)? = nil) {
        let prepared = withSession { session -> Bool in
            if let homeSave {
                return session.withHomeSave(startState: homeSave.startState, confirmMode: homeSave.confirmMode) {
                    session.prepareSave(shutdown: shutdown)
                }
            }
            return session.prepareSave(shutdown: shutdown)
        } ?? false
        var scan = ProxyClients.Scan()
        if prepared, let displayName {
            let timeout = withSession { $0.resources.saveYourselfTimeout } ?? 5
            scan = ProxyClients.notify(displayName: displayName, timeout: timeout)
        }
        exitLock.withLock { proxyScan = scan }
    }

    private func stopAll() {
        let running = exitLock.withLock { () -> [SessionChild] in
            guard !isStopping else { return [] }
            isStopping = true
            return children
        }
        for child in running { child.send(SIGTERM) }
        BackgroundWork.run(after: 5) {
            for child in running { child.send(SIGKILL) }
        }
    }

    /// Those who asked for the end of the session hear whether it comes.
    private func answerExitRequests(_ ends: Bool) {
        let replies = exitLock.withLock {
            defer { exitReplies = [] }
            return exitReplies
        }
        replies.forEach { $0(ends) }
    }

    func finishSession() {
        let isFirst = exitLock.withLock {
            guard !isStopping, !isFinishing else { return false }
            isFinishing = true
            return true
        }
        guard isFirst else { return }
        // The window manager may be gone before this is done: `run` waits
        // for the answers and the exit script too.
        childExitGroup.enter()
        defer { childExitGroup.leave() }

        if saveForShutdown() == .cancelled {
            exitLock.withLock { (isFinishing, power) = (false, nil) }
            return answerExitRequests(false)
        }
        answerExitRequests(true)
        sessionScripts.runExitOnce()
        stopAll()
    }

    /// Saves the session that ends. Every client may still say no.
    private func saveForShutdown() -> ShutdownSave {
        guard let xsmpServer, xsmpServer.connectedClientCount > 0 else {
            beginSave(shutdown: true)
            completeSave(shutdown: true)
            return .completed
        }
        shutdownCondition.withLock { shutdownSave = .waiting }
        // The directory the clients save into is ready before they are told.
        messaging?.announce("DtActivity_Beginning")
        beginSave(shutdown: true)
        var outcome = ShutdownSave.waiting
        if xsmpServer.startSave(shutdown: true, interactStyle: 2, fast: false) {
            let deadline = Date().addingTimeInterval(15)
            outcome = shutdownCondition.withLock {
                while shutdownSave == .waiting, shutdownCondition.wait(until: deadline) {}
                return shutdownSave
            }
        }
        // A save that timed out is still written with what the clients
        // have set so far.
        if outcome == .waiting {
            completeSave(shutdown: true)
            xsmpServer.tellClientsToExit()
        }
        return outcome
    }

    /// `CompleteSave` with the clients connected now.
    func completeSave(shutdown: Bool) {
        let clients = xsmpServer?.clientSnapshots() ?? []
        let scan = exitLock.withLock {
            defer { proxyScan = ProxyClients.Scan() }
            return proxyScan
        }
        let proxies = displayName.map { ProxyClients.records(displayName: $0, scan: scan) } ?? []
        withSession { session in
            session.completeSave(clients: clients, proxyClients: proxies, screens: scan.xsmpScreens,
                                 shutdown: shutdown, runDiscardCommands: { self.runDiscardCommands($0) })
        }
        messaging?.announce("DtActivity_Began")
    }
}
