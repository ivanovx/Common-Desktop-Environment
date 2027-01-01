import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// Minimize and restore.
extension WindowManager {
    func minimize(_ managed: ManagedWindow) {
        let leader = transientLeader(of: managed)
        guard leader.policy.canMinimize else { return }
        let tree = transientTree(of: leader)
        let containsActiveWindow = activeClient.map { active in
            tree.contains(where: { $0.client == active })
        } ?? false
        for member in tree.reversed() {
            member.minimized = true
            setWMState(member.client, state: 3)
            publishWindowState(member)
            XUnmapWindow(display, member.frame)
            member.decoration.release()
            if member.active { member.active = false }
        }
        if let pointerColormapClient, tree.contains(where: { $0.client == pointerColormapClient }) {
            self.pointerColormapClient = nil
            if focusConfiguration.colormap == .pointer { installActiveColormap() }
        }
        installModalGrab()
        invalidateFrontPanel()
        if resources.lowerOnIconify { lowerWindow(leader.frame) }
        guard containsActiveWindow else { return }

        activeClient = nil
        XDeleteProperty(display, root, known.netActiveWindow)
        XSetInputFocus(display, root, 1, 0)
        let treeWindows = Set(tree.map(\.client))
        if let next = bestPreviousFocus(excluding: treeWindows) {
            activate(next)
        } else {
            installActiveColormap()
            for member in tree { draw(member) }
        }
    }

    /// Every window of the tree is no longer an icon.
    func showMembers(ofTree leader: ManagedWindow) {
        for member in transientTree(of: leader) {
            member.minimized = false
            if isVisible(member) {
                XMapWindow(display, member.client)
                XMapWindow(display, member.frame)
            }
            setWMState(member.client, state: 1)
            publishWindowState(member)
        }
    }

    @discardableResult
    func deiconify(_ managed: ManagedWindow) -> Bool {
        let leader = transientLeader(of: managed)
        guard leader.minimized else { return false }
        showMembers(ofTree: leader)
        _ = tileFourWindowsIfReady()
        invalidateFrontPanel()
        return true
    }

    func restore(_ managed: ManagedWindow) {
        if deiconify(managed) {
            if resources.deiconifyKeyFocus { activate(managed) }
            return
        }
        restoreGeometry(managed)
    }
}
