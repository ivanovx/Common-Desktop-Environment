import CDEWork
import Dispatch
import Foundation
import enum DtSvcCore.ShortCommand
#if canImport(Glibc)
import Glibc
#endif

extension SessionSupervisor {
    func enterBusy() -> Bool {
        exitLock.lock()
        defer { exitLock.unlock() }
        guard !busy, !isFinishing, !isStopping else { return false }
        busy = true
        return true
    }

    func leaveBusy() {
        exitLock.lock()
        busy = false
        exitLock.unlock()
    }

    /// A save while the session goes on (dtstyle, Save_Session): the
    /// directory, the pre-XSMP clients, then XSMP; the rest is
    /// `completeSave` when the XSMP clients are done.
    func saveSession(shutdown: Bool, saveType: Int32, interactStyle: Int32, fast: Bool,
                             homeSave: (startState: Int, confirmMode: Int)?) {
        guard enterBusy() else { return }
        defer { leaveBusy() }
        messaging?.announce("DtActivity_Beginning")
        beginSave(shutdown: shutdown, homeSave: homeSave)
        if let xsmpServer, xsmpServer.connectedClientCount > 0,
           xsmpServer.startSave(saveType: saveType, shutdown: shutdown, interactStyle: interactStyle, fast: fast) {
            // SAVE_DONE completes it.
        } else {
            completeSave(shutdown: shutdown)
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
        exitLock.lock()
        proxyScan = scan
        exitLock.unlock()
    }

    private func stopAll() {
        exitLock.lock()
        guard !isStopping else { exitLock.unlock(); return }
        isStopping = true
        exitLock.unlock()
        let running = children.filter { $0.process.isRunning }
        for child in running { child.process.terminate() }
        BackgroundWork.run(after: 5) {
            for child in running where child.process.isRunning {
                _ = kill(child.process.processIdentifier, SIGKILL)
            }
        }
    }

    func finishSession() {
        exitLock.lock()
        guard !isStopping, !isFinishing else { exitLock.unlock(); return }
        isFinishing = true
        exitLock.unlock()

        if let xsmpServer, xsmpServer.connectedClientCount > 0 {
            shutdownCondition.lock()
            shutdownSaveCompleted = false
            shutdownSaveCancelled = false
            shutdownCondition.unlock()
            // The directory the clients save into is ready before they are told.
            messaging?.announce("DtActivity_Beginning")
            beginSave(shutdown: true)
            if xsmpServer.startSave(shutdown: true, interactStyle: 2, fast: false) {
                shutdownCondition.lock()
                let deadline = Date().addingTimeInterval(15)
                while !shutdownSaveCompleted && !shutdownSaveCancelled {
                    if !shutdownCondition.wait(until: deadline) { break }
                }
                let cancelled = shutdownSaveCancelled
                let completed = shutdownSaveCompleted
                shutdownCondition.unlock()
                if cancelled {
                    exitLock.lock()
                    isFinishing = false
                    let replies = exitReplies
                    exitReplies = []
                    exitLock.unlock()
                    replies.forEach { $0(false) }
                    return
                }
                // A save that timed out is still written with what the
                // clients have set so far.
                if !completed {
                    completeSave(shutdown: true)
                    xsmpServer.tellClientsToExit()
                }
            } else {
                completeSave(shutdown: true)
                xsmpServer.tellClientsToExit()
            }
        } else {
            beginSave(shutdown: true)
            completeSave(shutdown: true)
        }
        exitLock.lock()
        let replies = exitReplies
        exitReplies = []
        exitLock.unlock()
        replies.forEach { $0(true) }
        sessionScripts.runExitOnce()
        stopAll()
    }

    /// `CompleteSave` with the clients connected now.
    func completeSave(shutdown: Bool) {
        let clients = xsmpServer?.clientSnapshots() ?? []
        exitLock.lock()
        let scan = proxyScan
        proxyScan = ProxyClients.Scan()
        exitLock.unlock()
        let proxies = displayName.map { ProxyClients.records(displayName: $0, scan: scan) } ?? []
        withSession { session in
            session.completeSave(clients: clients, proxyClients: proxies, screens: scan.xsmpScreens,
                                 shutdown: shutdown, runDiscardCommands: { self.runDiscardCommands($0) })
        }
        messaging?.announce("DtActivity_Began")
    }
}
