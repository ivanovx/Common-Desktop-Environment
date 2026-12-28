import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// ICCCM/EWMH property readers and writers.
extension WindowManager {
    func publishWindowState(_ managed: ManagedWindow) {
        var atoms: [Atom] = []
        if managed.restoreGeometry != nil {
            atoms.append(contentsOf: [known.netWmStateMaximizedVert, known.netWmStateMaximizedHorz])
        }
        if managed.minimized { atoms.append(known.netWmStateHidden) }
        if managed.alwaysOnTop { atoms.append(known.netWmStateAbove) }
        if managed.alwaysBelow { atoms.append(known.netWmStateBelow) }
        if managed.fullscreenGeometry != nil { atoms.append(known.netWmStateFullscreen) }
        if managed.demandsAttention { atoms.append(known.netWmStateDemandsAttention) }
        if managed.modal { atoms.append(known.netWmStateModal) }
        if managed.workspace == nil { atoms.append(self.atoms["_NET_WM_STATE_STICKY"]) }
        if managed.skipTaskbar { atoms.append(known.netWmStateSkipTaskbar) }
        if managed.skipPager { atoms.append(self.atoms["_NET_WM_STATE_SKIP_PAGER"]) }
        props.writeAtoms(atoms, to: managed.client, property: known.netWmState)
        invalidateStacking()
        invalidateFrontPanel()
    }

    func publishAllowedActions(_ managed: ManagedWindow) {
        var actions: [Atom] = []
        if managed.policy.canMove { actions.append(known.netWmActionMove) }
        if managed.policy.canResize { actions.append(known.netWmActionResize) }
        if managed.policy.canMinimize { actions.append(known.netWmActionMinimize) }
        if managed.policy.canMaximize {
            actions.append(contentsOf: [known.netWmActionMaximizeHorz, known.netWmActionMaximizeVert])
        }
        if managed.policy.canClose { actions.append(known.netWmActionClose) }
        actions.append(contentsOf: [
            atoms["_NET_WM_ACTION_FULLSCREEN"], atoms["_NET_WM_ACTION_CHANGE_DESKTOP"],
            atoms["_NET_WM_ACTION_ABOVE"], atoms["_NET_WM_ACTION_BELOW"], atoms["_NET_WM_ACTION_STICK"],
        ])
        props.writeAtoms(actions, to: managed.client, property: known.netWmAllowedActions)
    }

    func publishFrameExtents(_ managed: ManagedWindow) {
        let metrics = managed.policy.metrics
        let values = [metrics.border, metrics.border, metrics.border + metrics.titleHeight, metrics.border]
        props.writeCardinals(values, to: managed.client, property: known.netFrameExtents)
    }

    func sendProtocol(_ protocolAtom: Atom, to client: Window, timestamp: Time) {
        props.sendClientMessage(to: client, window: client, type: known.wmProtocols,
                                data: (Int(protocolAtom), Int(truncatingIfNeeded: timestamp), 0, 0, 0))
        XFlush(display)
    }

    func setWMState(_ client: Window, state: Int) {
        props.writeLongs([state, 0], to: client, property: known.wmState, type: known.wmState)
    }

    func publishClientList() {
        let clients = clientListOrder.filter { windows[$0] != nil } + desktopWindows.all.sorted()
        props.writeWindows(clients, to: root, property: known.netClientList)
        invalidateStacking()
        invalidateFrontPanel()
    }
}
