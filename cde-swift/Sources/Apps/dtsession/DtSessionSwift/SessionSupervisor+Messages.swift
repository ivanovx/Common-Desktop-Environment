import CDEFreedesktop
import CDEWork
import Foundation
import enum DtSvcCore.ShortCommand
#if canImport(Glibc)
import Glibc
#endif

extension SessionSupervisor {
    // MARK: - messages (SmCommun.c)

    /// What dtwm and dtstyle send to the session window.
    func handleSessionWindowEvent(_ event: SessionWindowEvent) {
        switch event {
        case .windowManagerReady:
            readyCondition.withLock {
                readyCount += 1
                readyCondition.broadcast()
            }
        case .exitSession:
            print("dtsession-swift: window manager requested session exit")
            BackgroundWork.dedicated { self.finishSession() }
        case .lockDisplay:
            locker.lockScreen()
        case .windowAcknowledged:
            break
        case .saveToHome(let startState, let confirmMode):
            BackgroundWork.dedicated {
                self.saveSession(shutdown: false, saveType: 1, interactStyle: 0, fast: false,
                                 homeSave: (startState, confirmMode))
            }
        case .restoreDefault(let which):
            withSession { $0.restoreDefault(which) }
        case .stateChanged(let state, let flags):
            withSession { $0.stateChanged(state, flags: flags) }
            updateIdleScreen()
        case .saverListChanged(let list):
            withSession { $0.saverListChanged(list) }
            updateIdleScreen()
        case .settingsChanged(let which):
            withSession { $0.settingsChanged(which) }
        }
    }

    /// The requests from the session bus.
    func handleSessionRequest(_ request: SessionRequest) {
        switch request {
        case .lockDisplay:
            locker.lockScreen()
        case .exitSession(let power, let finish):
            exitLock.withLock {
                if !isFinishing, !isStopping { self.power = power }
                exitReplies.append(finish)
            }
            BackgroundWork.dedicated { self.finishSession() }
        case .reloadResources:
            BackgroundWork.dedicated {
                guard self.enterBusy() else { return }
                self.withSession { $0.reloadResources() }
                self.leaveBusy()
            }
        case .saveSession(let save):
            BackgroundWork.dedicated {
                if let count = save.numSessionsBackedup { self.withSession { $0.setNumberOfBackups(count) } }
                if save.shutdown {
                    self.finishSession()
                } else {
                    self.saveSession(shutdown: false, saveType: save.saveType,
                                     interactStyle: save.interactStyle, fast: save.fast, homeSave: nil)
                }
            }
        }
    }

    /// The saver and the lock follow the settings; in the loop of the window.
    func updateIdleScreen() {
        if let settings = withSession({ $0.resources.saver }) { sessionWindow?.idle?.settings = settings }
    }

    func handleXSMPEvent(_ event: XSMPEvent) {
        switch event {
        case .registered(let clientID): print("dtsession-swift: XSMP client registered: \(clientID)")
        case .closed: print("dtsession-swift: XSMP client disconnected")
        case .interactionGranted: print("dtsession-swift: granted XSMP interaction request")
        case .propertiesChanged: break
        case .saveRequest(let shutdown, let isGlobal):
            // A global save request saves the session: its directory first.
            if isGlobal { beginSave(shutdown: shutdown) }
        case .saved(let success, let shutdown):
            print("dtsession-swift: XSMP save phase completed (success=\(success))")
            if success { completeSave(shutdown: shutdown) }
            endShutdownSave(.completed)
        case .shutdownCancelled:
            print("dtsession-swift: XSMP shutdown was cancelled")
            withSession { $0.cancelSave() }
            endShutdownSave(.cancelled)
        }
    }

    private func endShutdownSave(_ outcome: ShutdownSave) {
        shutdownCondition.withLock {
            shutdownSave = outcome
            shutdownCondition.broadcast()
        }
    }
}
