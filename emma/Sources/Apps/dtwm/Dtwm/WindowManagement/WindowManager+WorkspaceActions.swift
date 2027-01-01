import DtwmCore
import Foundation

// The f.* functions that change the workspaces.
extension WindowManager {
    /// f.create_workspace
    func createWorkspace(named name: String) {
        let workspaceName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Workspace \(workspaces.count + 1)" : name
        guard workspaces.count < WorkspaceState.maximumCount else {
            report("cannot create workspace: maximum of \(WorkspaceState.maximumCount) reached")
            return
        }
        guard workspaces.create(named: workspaceName) != nil else {
            report("cannot create workspace with duplicate or empty name: \(workspaceName)")
            return
        }
        publishWorkspaceProperties()
        updateWorkarea()
        rebuildWorkspaceBridge()
    }

    /// f.delete_workspace; without a name, the current one.
    func deleteWorkspace(named name: String) {
        let index = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? workspaces.current : (workspaces.index(named: name) ?? edsBridge?.workspaceIndex(named: name))
        guard let index, workspaces.count > 1 else {
            report("cannot delete workspace: \(name)")
            return
        }
        deleteWorkspace(at: index)
    }

    /// f.change_workspace_title: `name=title`, or only the title of the current one.
    func changeWorkspaceTitle(_ specification: String) {
        let parts = specification.split(separator: "=", maxSplits: 1).map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let index: Int
        let title: String
        if parts.count == 2, let namedIndex = workspaces.index(named: parts[0]) {
            index = namedIndex
            title = parts[1]
        } else {
            index = workspaces.current
            title = specification
        }
        guard workspaces.rename(at: index, to: title) else {
            report("cannot change workspace title: \(specification)")
            return
        }
        publishWorkspaceProperties()
        rebuildWorkspaceBridge()
    }

    /// f.remove_from_workspace, together with the dialogs of the window.
    func removeFromCurrentWorkspace(_ managed: ManagedWindow) {
        for member in transientTree(of: transientLeader(of: managed)) {
            var occupied = member.occupiedWorkspaces ?? Set(0..<workspaces.count)
            guard occupied.count > 1 else { continue }
            occupied.remove(workspaces.current)
            member.occupiedWorkspaces = occupied
            member.workspace = occupied.contains(workspaces.current)
                ? workspaces.current : occupied.min()
            member.hasExplicitWorkspace = true
            publishWindowWorkspace(member)
            updateVisibility(member)
        }
        reconcileActiveWindow()
    }
}
