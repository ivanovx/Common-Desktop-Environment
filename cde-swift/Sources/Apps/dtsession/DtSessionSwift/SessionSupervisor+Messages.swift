import CDEFreedesktop
import CDEWork
import Dispatch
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
            readyCondition.lock()
            readyCount += 1
            readyCondition.broadcast()
            readyCondition.unlock()
        case .exitSession:
            print("dtsession-swift: window manager requested session exit")
            BackgroundWork.dedicated { self.finishSession() }
        case .lockDisplay:
            lockDisplay()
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
        case .saverListChanged(let list):
            withSession { $0.saverListChanged(list) }
        case .settingsChanged(let which):
            withSession { $0.settingsChanged(which) }
        }
    }

    /// The requests from the session bus.
    func handleSessionRequest(_ request: SessionRequest) {
        switch request {
        case .lockDisplay:
            lockDisplay()
        case .exitSession(let finish):
            exitLock.lock()
            exitReplies.append(finish)
            exitLock.unlock()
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

    /// The screen lock is stage 4 of the migration (SmLock, SmAuth).
    private func lockDisplay() {
        fputs("dtsession-swift: lock request received; the Swift screen lock is not implemented yet\n", stderr)
    }

    func handleXSMPEvent(_ event: Int32, client: UnsafeMutableRawPointer?,
                                 value: String?, first: Int32, second: Int32,
                                 third: Int32, fourth: Int32) {
        switch event {
        case XSMPEvent.registered.rawValue:
            print("dtsession-swift: XSMP client registered: \(value ?? "(no client ID)")")
        case XSMPEvent.saveRequest.rawValue:
            print("dtsession-swift: XSMP save request (type=\(first), shutdown=\(second != 0), interaction=\(third), fast=\((fourth & 1) != 0), global=\((fourth & 2) != 0))")
            // A global save request saves the session: its directory first.
            if (fourth & 2) != 0 { beginSave(shutdown: second != 0) }
        case XSMPEvent.saveDone.rawValue:
            if client == nil {
                print("dtsession-swift: XSMP save phase completed (success=\(first != 0))")
                if first != 0 { completeSave(shutdown: second != 0) }
                shutdownCondition.lock()
                shutdownSaveCompleted = true
                shutdownCondition.broadcast()
                shutdownCondition.unlock()
            }
        case XSMPEvent.phase2Request.rawValue:
            print("dtsession-swift: XSMP client requested save phase two")
        case XSMPEvent.interactRequest.rawValue:
            print("dtsession-swift: granted XSMP interaction request (dialog type=\(first))")
        case XSMPEvent.interactDone.rawValue:
            if first != 0 { print("dtsession-swift: XSMP client cancelled shutdown") }
        case XSMPEvent.closed.rawValue:
            print("dtsession-swift: XSMP client disconnected")
        case XSMPEvent.propertiesChanged.rawValue:
            print("dtsession-swift: XSMP client properties changed")
        case XSMPEvent.shutdownCancelled.rawValue:
            print("dtsession-swift: XSMP shutdown was cancelled")
            withSession { $0.cancelSave() }
            shutdownCondition.lock()
            shutdownSaveCancelled = true
            shutdownCondition.broadcast()
            shutdownCondition.unlock()
        default:
            break
        }
    }
}
