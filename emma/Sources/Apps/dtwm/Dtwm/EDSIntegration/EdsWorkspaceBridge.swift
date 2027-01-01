import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation

final class EdsWorkspaceBridge {
    private let display: OpaquePointer
    private let props: XProperties
    private let root: Window
    let window: Window
    private let motifInfo: Atom
    private let workspaceList: Atom
    private let workspaceCurrent: Atom
    private let requestProperty: Atom
    private let workspaceAtoms: [Atom]

    init(display: OpaquePointer, root: Window, props: XProperties, workspaces: WorkspaceState) throws {
        self.display = display
        self.props = props
        self.root = root
        motifInfo = XInternAtom(display, "_MOTIF_WM_INFO", 0)
        workspaceList = XInternAtom(display, "_DT_WORKSPACE_LIST", 0)
        workspaceCurrent = XInternAtom(display, "_DT_WORKSPACE_CURRENT", 0)
        requestProperty = XInternAtom(display, "_DT_WM_REQUEST", 0)
        workspaceAtoms = (0..<workspaces.count).map {
            XInternAtom(display, "workspace\($0 + 1)", 0)
        }
        let protocolWindow = XCreateSimpleWindow(display, root, -100, -100, 1, 1, 0, 0, 0)
        guard protocolWindow != 0 else { throw EdsWorkspaceBridgeError.windowCreationFailed }
        window = protocolWindow
        XSelectInput(display, window, 1 << 22)

        props.writeAtoms(workspaceAtoms, to: window, property: workspaceList)
        for index in 0..<workspaces.count {
            guard let title = workspaces.name(for: index) else { continue }
            let property = XInternAtom(display, "_DT_WORKSPACE_INFO_workspace\(index + 1)", 0)
            let fields = [title, "0", "0x0", "0x0", "0x0", "0", "0", "0x0"]
            let bytes = Array((fields.joined(separator: "\0") + "\0").utf8)
            props.writeBytes(bytes, to: window, property: property, type: XPredefinedAtom.string)
        }
        publishCurrent(workspaces.current)
        props.writeLongs([2, Int(window)], to: root, property: motifInfo, type: motifInfo)
    }

    deinit {
        XDeleteProperty(display, root, motifInfo)
        XDestroyWindow(display, window)
    }

    func publishCurrent(_ index: Int) {
        guard workspaceAtoms.indices.contains(index) else { return }
        props.writeAtoms([workspaceAtoms[index]], to: window, property: workspaceCurrent)
    }

    func requests(for event: XPropertyEvent) -> [WorkspaceCommand] {
        guard event.window == window, event.atom == requestProperty, event.state == 0 else { return [] }
        let value = props.read(from: window, property: requestProperty, limit: 16_384, deleting: true)
        if let value, value.type == 0 { return [] }
        guard let value, value.type == XPredefinedAtom.string, value.isComplete, let bytes = value.bytes else {
            FileHandle.standardError.write(Data("dtwm: invalid or oversized EDS workspace request\n".utf8))
            return []
        }
        return bytes.split(separator: 0).compactMap { part in
            let request = String(decoding: part, as: UTF8.self)
            guard let command = WorkspaceCommand.parse(request) else {
                FileHandle.standardError.write(Data("dtwm: unsupported EDS request: \(request)\n".utf8))
                return nil
            }
            return command
        }
    }

    func workspaceIndex(named name: String) -> Int? {
        (0..<workspaceAtoms.count).first { name == "workspace\($0 + 1)" }
    }

    func workspaceIndex(for atom: Atom) -> Int? {
        workspaceAtoms.firstIndex(of: atom)
    }

    func atom(for workspace: Int) -> Atom? {
        workspaceAtoms.indices.contains(workspace) ? workspaceAtoms[workspace] : nil
    }

    func publishPresence(for client: Window, workspaces: Set<Int>?) {
        let presence = XInternAtom(display, "_DT_WORKSPACE_PRESENCE", 0)
        let atoms = workspaces.map { $0.compactMap(atom(for:)) } ?? workspaceAtoms
        props.writeLongs(atoms.map { Int($0) }, to: client, property: presence, type: presence)
    }
}
