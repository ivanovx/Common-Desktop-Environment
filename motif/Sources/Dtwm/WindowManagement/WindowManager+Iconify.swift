import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

// Minimize, restore and icon placement.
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
            if member.active { member.active = false }
            member.icon?.hide()
            iconBoxes[member.workspace ?? workspaces.current]?.add(
                client: member.client,
                title: member.title,
                pixmap: member.iconPixmap,
                mask: member.iconMask,
                minimumSize: resources.iconImageMinimum ?? (16, 16),
                maximumSize: resources.iconImageMaximum ?? (50, 50),
                foreground: member.clientResources.iconImageForeground,
                background: member.clientResources.iconImageBackground
            )
        }
        if let pointerColormapClient, tree.contains(where: { $0.client == pointerColormapClient }) {
            self.pointerColormapClient = nil
            if focusConfiguration.colormap == .pointer { installActiveColormap() }
        }
        installModalGrab()
        invalidateFrontPanel()
        if resources.lowerOnIconify { XLowerWindow(display, leader.frame) }
        showIcon(for: leader)
        guard containsActiveWindow else { return }

        activeClient = nil
        XDeleteProperty(display, root, netActiveWindow)
        XSetInputFocus(display, root, 1, 0)
        let treeWindows = Set(tree.map(\.client))
        if let next = bestPreviousFocus(excluding: treeWindows) {
            activate(next)
        } else {
            installActiveColormap()
            for member in tree { draw(member) }
        }
    }

    @discardableResult
    func deiconify(_ managed: ManagedWindow) -> Bool {
        let leader = transientLeader(of: managed)
        guard leader.minimized else { return false }
        for member in transientTree(of: leader) {
            member.minimized = false
            removeFromIconBox(member)
            if isVisible(member) {
                XMapWindow(display, member.client)
                XMapWindow(display, member.frame)
            }
            setWMState(member.client, state: 1)
            publishWindowState(member)
        }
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

    func removeFromIconBox(_ managed: ManagedWindow) {
        for box in iconBoxes.values {
            box.remove(client: managed.client)
        }
        iconPlaces.removeValue(forKey: managed.client)
    }

    func showIcon(for managed: ManagedWindow) {
        // This desktop uses the bottom task list as the single place to find
        // minimized windows. Do not create legacy desktop icons or a separate
        // CDE Icon Box; the task button remains available to restore the client.
        managed.icon?.hide()
    }

    func packIcons() {
        let width = Int(XDisplayWidth(display, screen))
        let height = Int(XDisplayHeight(display, screen))
        if resources.iconAutoPlace {
            let grid = IconPlacementGrid(
                resource: resources.iconPlacement,
                width: width,
                height: height,
                margin: resources.iconPlacementMargin
            )
            let icons = windows.values.filter { $0.minimized && $0.icon != nil }.sorted {
                let left = iconPlaces[$0.client] ?? Int.max
                let right = iconPlaces[$1.client] ?? Int.max
                return left == right ? $0.client < $1.client : left < right
            }
            for (place, managed) in icons.prefix(grid.totalPlaces).enumerated() {
                let position = grid.position(for: place)
                iconPlaces[managed.client] = place
                if let icon = managed.icon {
                    XMoveWindow(display, icon.window, Int32(position.x), Int32(position.y))
                }
            }
        }
        for box in iconBoxes.values {
            box.render()
            XRaiseWindow(display, box.window)
        }
    }
}
