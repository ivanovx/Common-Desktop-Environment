import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// Window stacking order and transient families.
extension WindowManager {
    /// The stacking order changed: it is read and published once, when the
    /// batch commits, or earlier when `windowOrder` is asked for.
    func invalidateStacking() { stackingChanged = true }

    /// Reads the order from the server (a round trip) and publishes it.
    func publishClientStackingList() {
        stackingChanged = false
        var rootReturn: Window = 0
        var parentReturn: Window = 0
        var children: UnsafeMutablePointer<Window>?
        var count: UInt32 = 0
        var stacking: [Window] = []
        var stackedClients: [Window] = []
        if XQueryTree(display, root, &rootReturn, &parentReturn, &children, &count) != 0 {
            if let children {
                defer { XFree(children) }
                for index in 0..<Int(count) {
                    let child = children[index]
                    if let client = clientForFrame[child], windows[client] != nil {
                        stacking.append(client)
                        stackedClients.append(client)
                    } else if desktopWindows.contains(child) {
                        stacking.append(child)
                    }
                }
            }
        }
        let stackedSet = Set(stackedClients)
        stackOrder = stackedClients + stackOrder.filter { !stackedSet.contains($0) && windows[$0] != nil }
        guard stacking != publishedStacking else { return }
        publishedStacking = stacking
        writeWindowList(stacking, property: known.netClientListStacking)
    }

    func restack(
        _ managed: [ManagedWindow],
        relativeTo sibling: ManagedWindow?,
        below: Bool
    ) {
        let unique = managed.reduce(into: [ManagedWindow]()) { result, window in
            if !result.contains(where: { $0.client == window.client }) { result.append(window) }
        }.filter { isVisible($0) && !$0.minimized && $0.client != sibling?.client }
        if let sibling {
            // Each request is relative to the preceding window. For a Below
            // stack, reverse the order so descendants remain above parents.
            let ordered = below ? Array(unique.reversed()) : unique
            var previous = sibling.frame
            for member in ordered {
                var changes = XWindowChanges()
                changes.sibling = previous
                changes.stack_mode = below ? Int32(1) : Int32(0)
                XConfigureWindow(display, member.frame, UInt32(1 << 5 | 1 << 6), &changes)
                previous = member.frame
            }
        } else {
            // XRestackWindows takes a top-to-bottom list. transientTree is
            // parent-first, so reverse it to keep each transient above its
            // parent while raising the complete family.
            //
            // XRestackWindows never moves the first window of the list, it
            // only stacks the others below it, so the head is raised first.
            // Docks head the list: an ordinary window must not cover the
            // panel, or clicks on Launch go to that window. Fullscreen
            // families are the exception and go above the docks.
            let frames = unique.reversed().map(\.frame)
            guard !frames.isEmpty else { return }
            let coversDocks = unique.contains { $0.fullscreenGeometry != nil }
            var order = (coversDocks ? [] : dockWindows()) + frames
            XRaiseWindow(display, order[0])
            order.withUnsafeMutableBufferPointer { buffer in
                guard let base = buffer.baseAddress, buffer.count > 1 else { return }
                XRestackWindows(display, base, Int32(buffer.count))
            }
        }
        invalidateStacking()
    }

    /// Notifications, then the panels: the built-in one first, then external _NET_WM_WINDOW_TYPE_DOCK clients.
    func dockWindows() -> [Window] {
        var docks = externalDocks.sorted()
        if let panel = frontPanel?.window, panel != 0 {
            docks.removeAll { $0 == panel }
            docks.insert(panel, at: 0)
        }
        if let popups = notifications?.windows, !popups.isEmpty { docks.insert(contentsOf: popups, at: 0) }
        return docks
    }

    /// New frames are created on top of the stack; tuck them under the panel.
    func placeBelowDocks(_ frame: Window) {
        var order = dockWindows()
        guard !order.isEmpty else { return }
        order.append(frame)
        order.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            XRestackWindows(display, base, Int32(buffer.count))
        }
    }

    /// Keeps the desktop window at the very bottom; call after lowering
    /// anything, or the lowered window would disappear behind it.
    func lowerBackground() {
        for window in backgroundWindows { XLowerWindow(display, window) }
    }

    /// Lowers a frame or icon to the bottom, but above the desktop.
    func lowerWindow(_ window: Window) {
        XLowerWindow(display, window)
        lowerBackground()
    }

    func raiseDocks() {
        for dock in dockWindows().reversed() { XRaiseWindow(display, dock) }
    }

    func moveWindowsToStackEnd(_ clients: [Window]) {
        for client in clients {
            stackOrder.removeAll { $0 == client }
            stackOrder.append(client)
        }
    }

    func raiseTransientFamily(_ managed: ManagedWindow) {
        var ancestors: [ManagedWindow] = []
        var current = managed.transientFor
        var visited: Set<Window> = [managed.client]
        while let parent = current, visited.insert(parent).inserted, let leader = windows[parent] {
            ancestors.append(leader)
            current = leader.transientFor
        }
        let tree = ancestors.reversed().filter { isVisible($0) && !$0.minimized }
            + [managed]
            + transientTree(of: managed).dropFirst()
        restack(tree, relativeTo: nil, below: false)
        moveWindowsToStackEnd(tree.map(\.client))
    }

    func lowerTransientFamily(_ managed: ManagedWindow) {
        let leader = transientLeader(of: managed)
        let family = transientTree(of: leader).filter { isVisible($0) && !$0.minimized }
        for member in family.reversed() { XLowerWindow(display, member.frame) }
        lowerBackground()
        let familyClients = Set(family.map(\.client))
        stackOrder.removeAll { familyClients.contains($0) }
        stackOrder.insert(contentsOf: family.map(\.client), at: 0)
        invalidateStacking()
    }

    func raiseTransientWindows(of client: Window) {
        guard let managed = windows[client] else { return }
        restack(transientTree(of: managed).dropFirst().map { $0 }, relativeTo: managed, below: false)
    }

    func circleWindows(down: Bool, group: MwmWindowGroup) {
        var stack: [(managed: ManagedWindow, window: Window, geometry: FrameRect, isFrame: Bool)] = []
        for candidate in windowOrder.compactMap({ windows[$0] }) {
            guard isVisible(candidate) else { continue }
            let hasTransient = candidate.transientFor != nil || windows.values.contains {
                $0.transientFor == candidate.client
            }
            let target: Window
            let isFrame: Bool
            if candidate.minimized {
                guard group.contains(.icon), let icon = candidate.icon else { continue }
                target = icon.window
                isFrame = false
            } else {
                guard group.contains(.window) || (group.contains(.transient) && hasTransient) else { continue }
                target = candidate.frame
                isFrame = true
            }
            var geometry = FrameRect(x: 0, y: 0, width: 0, height: 0)
            var geometryRoot: Window = 0
            var x: Int32 = 0
            var y: Int32 = 0
            var width: UInt32 = 0
            var height: UInt32 = 0
            var border: UInt32 = 0
            var depth: UInt32 = 0
            guard XGetGeometry(display, target, &geometryRoot, &x, &y, &width, &height, &border, &depth) != 0 else {
                continue
            }
            var rootX: Int32 = 0
            var rootY: Int32 = 0
            var child: Window = 0
            _ = XTranslateCoordinates(display, target, root, 0, 0, &rootX, &rootY, &child)
            geometry = FrameRect(x: Int(rootX), y: Int(rootY), width: Int(width), height: Int(height))
            stack.append((candidate, target, geometry, isFrame))
        }
        guard stack.count > 1 else { return }
        func overlaps(_ lhs: FrameRect, _ rhs: FrameRect) -> Bool {
            let a = lhs
            let b = rhs
            return a.x < b.x + b.width && b.x < a.x + a.width
                && a.y < b.y + b.height && b.y < a.y + a.height
        }
        if down {
            for index in stack.indices.reversed() {
                let candidate = stack[index]
                if stack[..<index].contains(where: { overlaps(candidate.geometry, $0.geometry) }) {
                    if candidate.isFrame { lowerTransientFamily(candidate.managed) }
                    else { lowerWindow(candidate.window); invalidateStacking() }
                    return
                }
            }
        } else {
            for index in stack.indices {
                let candidate = stack[index]
                if stack.dropFirst(index + 1).contains(where: { overlaps(candidate.geometry, $0.geometry) }) {
                    if candidate.isFrame { raiseTransientFamily(candidate.managed) }
                    else { XRaiseWindow(display, candidate.window); invalidateStacking() }
                    return
                }
            }
        }
    }
}
