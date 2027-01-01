import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// Window-manager session persistence.
extension WindowManager {
    func loadSession() {
        do {
            guard let state = try sessionStore.load() else { return }
            restoredSessionWindows = state.windows
            if workspaces.contains(state.currentWorkspace) {
                if workspaces.select(state.currentWorkspace) {
                    // The root properties were published before the restore.
                    props.writeCardinal(workspaces.current, to: root, property: known.netCurrentDesktop)
                    edsBridge?.publishCurrent(workspaces.current)
                }
            }
        } catch {
            report("cannot load session \(sessionStore.fileURL.path): \(error)")
        }
    }

    /// Synchronous save, for XSMP SaveYourself and shutdown where the caller
    /// must know the result. Runs on the file loop so it is ordered after
    /// any background save still in flight.
    @discardableResult
    func saveSession() -> Bool {
        sessionSavePending = false
        scheduler.cancel("session-save")
        let state = sessionSnapshot()
        let store = sessionStore
        let failure: Error? = fileLoop.sync {
            do {
                try store.save(state)
                return nil
            } catch {
                return error
            }
        }
        if let failure {
            report("cannot save session \(sessionStore.fileURL.path): \(failure)")
            return false
        }
        return true
    }

    /// Batched save (window closed, geometry changed): snapshot on the X
    /// thread, encode and write the JSON on the file loop so the WM never
    /// blocks on the disk.
    func saveSessionInBackground() {
        sessionSavePending = false
        let state = sessionSnapshot()
        let store = sessionStore
        fileLoop.async { [mailbox] in
            do {
                try store.save(state)
            } catch {
                let message = "cannot save session \(store.fileURL.path): \(error)"
                mailbox.post { FileHandle.standardError.write(Data("dtwm: \(message)\n".utf8)) }
            }
        }
    }

    /// Session state built from cached values only: frame geometry from the
    /// last applied configuration and per-client identity cached until the
    /// client changes SM_CLIENT_ID/WM_CLIENT_ID/WM_COMMAND. The old path
    /// issued four to six X round trips per window on every save.
    func sessionSnapshot() -> WmSessionState {
        let states = windows.values.compactMap { managed -> WindowSessionState? in
            let geometry = managed.lastAppliedGeometry?.frame ?? currentFrameRect(managed)
            let identity = sessionIdentity(of: managed)
            guard !identity.identifier.isEmpty else { return nil }
            return WindowSessionState(
                clientIdentifier: identity.identifier,
                title: managed.title,
                command: identity.command,
                x: geometry.x,
                y: geometry.y,
                width: managed.clientWidth,
                height: managed.clientHeight,
                workspace: managed.workspace,
                occupiedWorkspaces: managed.occupiedWorkspaces?.sorted(),
                minimized: managed.minimized,
                maximized: managed.restoreGeometry != nil
            )
        }
        return WmSessionState(currentWorkspace: workspaces.current, windows: states)
    }

    func sessionIdentity(of managed: ManagedWindow) -> (identifier: String, command: [String]) {
        if let cached = managed.cachedSessionIdentity { return cached }
        let command = props.readStringList(from: managed.client, property: known.wmCommand)
        let identifier = props.readString(from: managed.client, property: known.smClientId)
            ?? props.readString(from: managed.client, property: known.wmClientId)
            ?? command.joined(separator: "\0")
        let identity = (identifier, command)
        managed.cachedSessionIdentity = identity
        return identity
    }

    func restoreSessionState(for managed: ManagedWindow) {
        // Nothing left to restore: skip the property round trips entirely.
        guard !restoredSessionWindows.isEmpty else { return }
        let identity = sessionIdentity(of: managed)
        let identifier = identity.identifier
        guard let index = restoredSessionWindows.firstIndex(where: {
            (!$0.clientIdentifier.isEmpty && $0.clientIdentifier == identifier)
                || (!$0.command.isEmpty && $0.command == identity.command)
                || (!$0.title.isEmpty && $0.title == managed.title)
        }) else { return }
        let state = restoredSessionWindows.remove(at: index)
        managed.restoredFromSession = true
        managed.workspace = state.workspace
        managed.occupiedWorkspaces = state.occupiedWorkspaces.map(Set.init) ?? state.workspace.map { Set([$0]) }
        managed.minimized = state.minimized
        managed.clientWidth = max(1, state.width)
        managed.clientHeight = max(1, state.height)
        let metrics = managed.policy.metrics
        applyGeometry(
            managed,
            frame: FrameRect(
                x: state.x,
                y: state.y,
                width: managed.clientWidth + metrics.border * 2,
                height: managed.clientHeight + metrics.titleHeight + metrics.border * 2
            )
        )
        if state.maximized && !state.minimized {
            maximize(managed)
        }
    }

    // MARK: The session manager

    /// Releases EDS dtsession's WaitForWM() loop once initialization is complete.
    func notifySessionManagerReady() { sendSessionManagerRequest(known.dtWmReady) }

    /// False without a session manager.
    @discardableResult
    func sendSessionManagerRequest(_ request: Atom) -> Bool {
        let info = props.readLongs(from: root, property: known.dtSmWindowInfo, type: known.dtSmWindowInfo, limit: 2)
        guard info.count >= 2, info[1] > 0 else { return false }
        let manager = Window(info[1])
        props.sendClientMessage(to: manager, window: manager, type: known.dtSmWmProtocol, data: (Int(request), 0, 0, 0, 0))
        XFlush(display)
        return true
    }
}
