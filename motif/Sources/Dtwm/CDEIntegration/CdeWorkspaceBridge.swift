import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation

enum CdeWorkspaceBridgeError: Error, CustomStringConvertible {
    case windowCreationFailed

    var description: String {
        switch self {
        case .windowCreationFailed:
            return "cannot create CDE workspace protocol window"
        }
    }
}

final class CdeWorkspaceBridge {
    private let display: OpaquePointer
    private let root: Window
    let window: Window
    private let motifInfo: Atom
    private let workspaceList: Atom
    private let workspaceCurrent: Atom
    private let requestProperty: Atom
    private let workspaceAtoms: [Atom]
    private let allWorkspaces: Atom

    init(display: OpaquePointer, root: Window, workspaces: WorkspaceState) throws {
        self.display = display
        self.root = root
        motifInfo = XInternAtom(display, "_MOTIF_WM_INFO", 0)
        workspaceList = XInternAtom(display, "_DT_WORKSPACE_LIST", 0)
        workspaceCurrent = XInternAtom(display, "_DT_WORKSPACE_CURRENT", 0)
        requestProperty = XInternAtom(display, "_DT_WM_REQUEST", 0)
        workspaceAtoms = (0..<workspaces.count).map {
            XInternAtom(display, "workspace\($0 + 1)", 0)
        }
        allWorkspaces = XInternAtom(display, "all", 0)
        let protocolWindow = XCreateSimpleWindow(display, root, -100, -100, 1, 1, 0, 0, 0)
        guard protocolWindow != 0 else { throw CdeWorkspaceBridgeError.windowCreationFailed }
        window = protocolWindow
        XSelectInput(display, window, 1 << 22)

        writeLongs(workspaceAtoms.map { Int($0) }, window: window, property: workspaceList, type: Atom(4))
        for index in 0..<workspaces.count {
            guard let title = workspaces.name(for: index) else { continue }
            let property = XInternAtom(display, "_DT_WORKSPACE_INFO_workspace\(index + 1)", 0)
            let fields = [title, "0", "0x0", "0x0", "0x0", "0", "0", "0x0"]
            let bytes = Array((fields.joined(separator: "\0") + "\0").utf8)
            bytes.withUnsafeBufferPointer { buffer in
                _ = XChangeProperty(
                    display, window, property, Atom(31), 8, 0,
                    buffer.baseAddress, Int32(buffer.count)
                )
            }
        }
        publishCurrent(workspaces.current)
        writeLongs([2, Int(window)], window: root, property: motifInfo, type: motifInfo)
    }

    deinit {
        XDeleteProperty(display, root, motifInfo)
        XDestroyWindow(display, window)
    }

    func publishCurrent(_ index: Int) {
        guard workspaceAtoms.indices.contains(index) else { return }
        writeLongs([Int(workspaceAtoms[index])], window: window, property: workspaceCurrent, type: Atom(4))
    }

    func requests(for event: XPropertyEvent) -> [WorkspaceCommand] {
        guard event.window == window, event.atom == requestProperty, event.state == 0 else { return [] }
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, window, requestProperty, 0, 16384, 1, 0,
            &type, &format, &count, &remaining, &data
        )
        defer { if let data { XFree(data) } }
        if status == 0 && type == 0 { return [] }
        guard status == 0, type == Atom(31), format == 8, remaining == 0, let data else {
            FileHandle.standardError.write(Data("dtwm: invalid or oversized CDE workspace request\n".utf8))
            return []
        }
        let bytes = UnsafeBufferPointer(start: data, count: Int(count))
        return bytes.split(separator: 0).compactMap { part in
            let request = String(decoding: part, as: UTF8.self)
            guard let command = WorkspaceCommand.parse(request) else {
                FileHandle.standardError.write(Data("dtwm: unsupported CDE request: \(request)\n".utf8))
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

    func isAllWorkspaces(_ atom: Atom) -> Bool { atom == allWorkspaces }

    func publishPresence(for client: Window, workspaces: Set<Int>?) {
        let presence = XInternAtom(display, "_DT_WORKSPACE_PRESENCE", 0)
        let atoms = workspaces.map { $0.compactMap(atom(for:)) } ?? workspaceAtoms
        writeLongs(atoms.map { Int($0) }, window: client, property: presence, type: presence)
    }

    private func writeLongs(_ values: [Int], window: Window, property: Atom, type: Atom) {
        values.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display, window, property, type, 32, 0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            )
        }
    }
}
