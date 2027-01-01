import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

extension WindowManager {
    func readTransientFor(_ client: Window) -> (isTransient: Bool, parent: Window?) {
        var parent: Window = 0
        guard props.mayHave(XPredefinedAtom.wmTransientFor, on: client),
              XGetTransientForHint(display, client, &parent) != 0 else { return (false, nil) }
        return (true, parent != 0 && parent != client && parent != root ? parent : nil)
    }

    func validTransientParent(_ parent: Window?, for client: Window) -> Window? {
        var current = parent
        var visited: Set<Window> = [client]
        while let window = current {
            guard visited.insert(window).inserted else {
                report("ignoring cyclic WM_TRANSIENT_FOR relationship for window \(client)")
                return nil
            }
            if let managed = windows[window] {
                current = managed.transientHint.parent
            } else {
                guard windowAttributes(for: window) != nil else { return nil }
                current = readTransientFor(window).parent
            }
        }
        return parent
    }

    /// Re-evaluate the whole graph when a parent is mapped or a transient hint
    /// changes. This handles children mapped before their parent and rejects
    /// cycles even when one link belonged to a not-yet-managed client.
    func resolveTransientRelationships() {
        var changed = false
        for managed in stackOrder.compactMap({ windows[$0] }) {
            let parent = managed.policy.inputMode == .systemModal
                ? nil
                : validTransientParent(managed.transientHint.parent, for: managed.client)
            if managed.transientFor != parent {
                managed.transientFor = parent
                changed = true
            }
            if !managed.hasExplicitWorkspace, let parent, let leader = windows[parent],
               managed.workspace != leader.workspace {
                managed.workspace = leader.workspace
                managed.occupiedWorkspaces = managed.workspace.map { Set([$0]) }
                publishWindowWorkspace(managed)
                updateVisibility(managed)
                changed = true
            }
        }
        guard changed else { return }
        installModalGrab()
        reconcileActiveWindow()
    }

    func transientLeader(of managed: ManagedWindow) -> ManagedWindow {
        var leader = managed
        var visited: Set<Window> = [managed.client]
        while let parent = leader.transientFor,
              visited.insert(parent).inserted,
              let next = windows[parent] {
            leader = next
        }
        return leader
    }

    func transientTree(of managed: ManagedWindow) -> [ManagedWindow] {
        var result: [ManagedWindow] = []
        var pending = [managed.client]
        var visited: Set<Window> = []
        while let client = pending.popLast() {
            guard visited.insert(client).inserted, let member = windows[client] else { continue }
            result.append(member)
            let children = windows.values
                .filter { $0.transientFor == client }
                .sorted { $0.client < $1.client }
                .map(\.client)
            pending.append(contentsOf: children.reversed())
        }
        return result
    }
}
