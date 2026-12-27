import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// CDE/EWMH workspaces, visibility and workspace presence.
extension WindowManager {
    func publishWorkspaceProperties() {
        writeCardinal(workspaces.count, to: root, property: known.netNumberOfDesktops)
        writeCardinal(workspaces.current, to: root, property: known.netCurrentDesktop)
        let names = (0..<workspaces.count).compactMap { workspaces.name(for: $0) }
        let encoded = Array((names.joined(separator: "\0") + "\0").utf8)
        encoded.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display,
                root,
                known.netDesktopNames,
                known.utf8String,
                8,
                0,
                buffer.baseAddress,
                Int32(buffer.count)
            )
        }
        invalidateFrontPanel()
    }

    func selectWorkspace(_ index: Int, activateVisible: Bool = true) {
        if windows.values.contains(where: {
            $0.policy.inputMode == .systemModal && isVisible($0) && !$0.minimized
        }) {
            return
        }
        guard index != workspaces.current, workspaces.select(index) else { return }
        XGrabServer(display)
        defer {
            XUngrabServer(display)
            XFlush(display)
        }
        writeCardinal(workspaces.current, to: root, property: known.netCurrentDesktop)
        cdeBridge?.publishCurrent(index)
        for managed in windows.values {
            updateVisibility(managed)
        }
        installModalGrab()
        for (workspace, box) in iconBoxes {
            workspace == workspaces.current ? box.show() : box.hide()
        }
        if let activeClient, let active = windows[activeClient], !isVisible(active) {
            active.active = false
            self.activeClient = nil
            XDeleteProperty(display, root, known.netActiveWindow)
            XSetInputFocus(display, root, 1, 0)
        }
        if activateVisible, let next = bestPreviousFocus(excluding: []) {
            activate(next)
        } else if activeClient == nil {
            installActiveColormap()
        }
        invalidateFrontPanel()
    }

    func updateVisibility(_ managed: ManagedWindow) {
        if isVisible(managed) && !managed.minimized {
            XMapWindow(display, managed.client)
            XMapWindow(display, managed.frame)
            managed.icon?.hide()
        } else {
            // Minimized windows are restored from the bottom task list. Keep
            // legacy desktop icons and Icon Box entries out of the workspace.
            managed.icon?.hide()
            XUnmapWindow(display, managed.frame)
            managed.decoration.release()
        }
    }

    func isVisible(_ managed: ManagedWindow) -> Bool {
        managed.occupiedWorkspaces == nil
            || managed.occupiedWorkspaces?.contains(workspaces.current) == true
    }

    /// Writes the window's workspace only when it changed. The WM selects
    /// PropertyChange on clients, so an unconditional write would come back
    /// as PropertyNotify(_NET_WM_DESKTOP) and be republished forever.
    func publishWindowWorkspace(_ managed: ManagedWindow) {
        let state = PublishedWorkspace(desktop: managed.workspace, presence: managed.occupiedWorkspaces)
        guard managed.publishedWorkspace != state else { return }
        managed.publishedWorkspace = state
        writeCardinal(managed.workspace ?? Int(UInt32.max), to: managed.client, property: known.netWmDesktop)
        cdeBridge?.publishPresence(for: managed.client, workspaces: managed.occupiedWorkspaces)
    }

    func readWorkspace(_ client: Window) -> (found: Bool, index: Int?) {
        guard let value = readCardinal(from: client, property: known.netWmDesktop) else { return (false, nil) }
        if value == Int(UInt32.max) || value == -1 { return (true, nil) }
        guard workspaces.contains(value) else { return (false, nil) }
        return (true, value)
    }

    func loadWorkspaceHints(for managed: ManagedWindow) {
        let values = readLongs(
            from: managed.client,
            property: known.dtWorkspaceHints,
            type: known.dtWorkspaceHints,
            limit: 256
        )
        guard values.count >= 4 else { return }
        let flags = values[1]
        let workspaceFlags = values[2]
        let count = max(0, values[3])
        if flags & 1 != 0, workspaceFlags & 1 != 0 {
            applyWorkspacePresence(nil, to: managed)
        } else if flags & 2 != 0, values.count >= 4 + count, let bridge = cdeBridge {
            let occupied = Set(values[4..<(4 + count)].compactMap {
                bridge.workspaceIndex(for: Atom(truncatingIfNeeded: $0))
            })
            applyWorkspacePresence(occupied, to: managed)
        }
    }

    /// CDE workspace membership changes operate on a transient tree. An empty
    /// explicit membership falls back to the active workspace, matching
    /// ProcessWorkspaceHints; nil denotes the persistent/all-workspaces case.
    func applyWorkspacePresence(_ selection: Set<Int>?, to managed: ManagedWindow) {
        let normalized: Set<Int>? = selection.map { requested in
            let valid = Set(requested.filter(workspaces.contains))
            return valid.isEmpty ? Set([workspaces.current]) : valid
        }
        let family = windows[managed.client] == nil
            ? [managed]
            : transientTree(of: transientLeader(of: managed))
        for member in family {
            member.occupiedWorkspaces = normalized
            member.workspace = normalized.map {
                $0.contains(workspaces.current) ? workspaces.current : ($0.min() ?? workspaces.current)
            }
            member.hasExplicitWorkspace = true
            publishWindowWorkspace(member)
            updateVisibility(member)
            if member.minimized { showIcon(for: member) }
        }
        reconcileActiveWindow()
    }

    func deleteWorkspace(at index: Int) {
        guard workspaces.contains(index), workspaces.count > 1 else { return }
        XGrabServer(display)
        defer {
            XUngrabServer(display)
            XFlush(display)
        }
        let deletedCurrentWorkspace = index == workspaces.current
        let followingWorkspace = index + 1 < workspaces.count ? index + 1 : 0
        let destinationBeforeRemoval = deletedCurrentWorkspace
            ? followingWorkspace
            : workspaces.current
        func remap(_ workspace: Int) -> Int {
            let survivingIndex = workspace == index ? destinationBeforeRemoval : workspace
            return survivingIndex > index ? survivingIndex - 1 : survivingIndex
        }
        let destination = remap(destinationBeforeRemoval)
        for managed in windows.values {
            if let workspace = managed.workspace {
                managed.workspace = remap(workspace)
            }
            if let occupied = managed.occupiedWorkspaces {
                var remapped = Set(occupied.filter { $0 != index }.map(remap))
                // CDE moves a window that lived only in the deleted
                // workspace to the default destination. Multi-workspace
                // windows simply lose the deleted membership.
                if remapped.isEmpty { remapped.insert(destination) }
                managed.occupiedWorkspaces = remapped
                if let workspace = managed.workspace, !remapped.contains(workspace) {
                    managed.workspace = remapped.contains(workspaces.current)
                        ? workspaces.current : remapped.min()
                }
            }
        }
        guard workspaces.delete(at: index) else { return }
        for box in iconBoxes.values { box.close() }
        iconBoxes.removeAll()
        workspaceForIconBox.removeAll()
        publishWorkspaceProperties()
        updateWorkarea()
        rebuildWorkspaceBridge()
        for managed in windows.values {
            publishWindowWorkspace(managed)
            updateVisibility(managed)
            if managed.minimized { showIcon(for: managed) }
        }
        installModalGrab()
        reconcileActiveWindow()
    }

    func rebuildWorkspaceBridge() {
        // Workspace atoms may change with the bridge; republish presence.
        for managed in windows.values { managed.publishedWorkspace = nil }
        cdeBridge = nil
        do {
            cdeBridge = try CdeWorkspaceBridge(display: display, root: root, workspaces: workspaces)
        } catch {
            report("cannot rebuild CDE workspace bridge: \(error)")
        }
    }

    func warpToScreen(_ name: String) {
        let target: Int32?
        if let numeric = Int32(name) {
            target = numeric
        } else {
            target = resources.screenNames.first(where: { $0.value == name })
                .map { Int32($0.key) }
        }
        guard let target, target >= 0, target < XScreenCount(display) else {
            report("unknown screen \(name)")
            return
        }
        let targetRoot = XRootWindow(display, target)
        XWarpPointer(
            display,
            0,
            targetRoot,
            0,
            0,
            0,
            0,
            Int32(XDisplayWidth(display, target) / 2),
            Int32(XDisplayHeight(display, target) / 2)
        )
    }

    func refreshWorkspaceWindows() {
        XClearArea(display, root, 0, 0, 0, 0, 1)
        for managed in windows.values where isVisible(managed) && !managed.minimized {
            XClearArea(display, managed.client, 0, 0, 0, 0, 1)
            draw(managed)
        }
        for managed in windows.values { managed.icon?.render(active: managed.active) }
        for box in iconBoxes.values { box.render() }
    }

    func refreshWindowTree(_ window: Window) {
        XClearArea(display, window, 0, 0, 0, 0, 1)
        var treeRoot: Window = 0
        var parent: Window = 0
        var children: UnsafeMutablePointer<Window>?
        var count: UInt32 = 0
        guard XQueryTree(display, window, &treeRoot, &parent, &children, &count) != 0,
              let children else { return }
        defer { XFree(children) }
        for index in 0..<Int(count) {
            refreshWindowTree(children[index])
        }
    }
}
