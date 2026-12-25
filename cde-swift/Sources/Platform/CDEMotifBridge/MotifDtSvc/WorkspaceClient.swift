import CX11
import MotifX11

/// One workspace as dtwm describes it.
public struct WorkspaceInfo: Equatable, Sendable {
    public var atom: Atom
    /// The name that does not change ("workspace1").
    public var name: String
    public var title: String
    public var colorSet: Int
    public var backdrop: String
}

/// The workspaces of dtwm, seen from another program (DtSvc WmWs*.c,
/// Wsm.c). It is the other end of dtwm's CdeWorkspaceBridge. Belongs to the
/// X11 thread. Every question goes to the server, so nothing here gets old.
public final class WorkspaceClient {
    private let display: OpaquePointer
    private let root: Window
    private let properties: XProperties
    private let atoms: AtomTable

    public init(display: OpaquePointer, root: Window) {
        self.display = display
        self.root = root
        atoms = AtomTable(display: display, names: [
            "_MOTIF_WM_INFO", "_DT_WORKSPACE_LIST", "_DT_WORKSPACE_CURRENT", "_DT_WORKSPACE_PRESENCE",
            "_DT_WORKSPACE_HINTS", "_DT_WM_REQUEST", "UTF8_STRING",
        ])
        properties = XProperties(display: display, utf8String: atoms["UTF8_STRING"])
    }

    /// The window of dtwm that holds the properties; nil without dtwm.
    public var managerWindow: Window? {
        let info = properties.readLongs(from: root, property: atoms["_MOTIF_WM_INFO"], type: 0, limit: 2)
        guard info.count == 2, info[1] != 0 else { return nil }
        return Window(info[1])
    }

    public var workspaces: [WorkspaceInfo] {
        guard let manager = managerWindow else { return [] }
        return properties.readAtoms(from: manager, property: atoms["_DT_WORKSPACE_LIST"]).compactMap { atom in
            guard let name = name(of: atom) else { return nil }
            let bytes = properties.readBytes(from: manager, property: XInternAtom(display, "_DT_WORKSPACE_INFO_\(name)", 0)) ?? []
            // Empty fields count, so this is not readStringList.
            let fields = bytes.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
            func field(_ index: Int) -> String { fields.indices.contains(index) ? fields[index] : "" }
            return WorkspaceInfo(atom: atom, name: name, title: field(0).isEmpty ? name : field(0),
                                 colorSet: Int(field(1)) ?? 0, backdrop: field(4))
        }
    }

    public var current: Atom? {
        managerWindow.flatMap { properties.readAtoms(from: $0, property: atoms["_DT_WORKSPACE_CURRENT"]).first }
    }

    /// Goes to a workspace, by its name or title.
    @discardableResult
    public func goTo(_ workspace: String) -> Bool {
        let quoted = workspace.reduce(into: "") { text, c in
            if c == "\"" || c == "\\" { text.append("\\") }
            text.append(c)
        }
        return request("f.goto_workspace \"\(quoted)\"")
    }

    /// Asks dtwm for a window manager function (`_DtWmRequest`).
    @discardableResult
    public func request(_ function: String) -> Bool {
        guard let manager = managerWindow else { return false }
        let bytes = Array(function.utf8) + [0], append: Int32 = 2
        XChangeProperty(display, manager, atoms["_DT_WM_REQUEST"], XPredefinedAtom.string, 8, append, bytes, Int32(bytes.count))
        XFlush(display)
        return true
    }

    /// Where a window is. dtwm writes this for the windows it manages.
    public func workspaces(of window: Window) -> [Atom] {
        properties.readLongs(from: window, property: atoms["_DT_WORKSPACE_PRESENCE"], type: 0, limit: 64).map { Atom($0) }
    }

    /// Where a window shall be, before it is mapped or later. Nil puts
    /// it in all of them.
    public func setWorkspaces(_ workspaces: [Atom]?, of window: Window) {
        // Version, the parts that are given, flags, the number of atoms.
        let flagsGiven = 1, workspacesGiven = 2, occupyAll = 1
        let values = workspaces.map { [1, workspacesGiven, 0, $0.count] + $0.map { Int($0) } } ?? [1, flagsGiven, occupyAll, 0]
        properties.writeLongs(values, to: window, property: atoms["_DT_WORKSPACE_HINTS"], type: atoms["_DT_WORKSPACE_HINTS"])
    }

    /// For PropertyNotify of `managerWindow`.
    public func selectChanges() {
        if let manager = managerWindow { XSelectInput(display, manager, XEventMask.propertyChange) }
    }

    private func name(of atom: Atom) -> String? {
        guard let name = XGetAtomName(display, atom) else { return nil }
        defer { XFree(name) }
        return String(cString: name)
    }
}
