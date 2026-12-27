import CX11
import MotifX11

/// What the panel tells the window manager and the session, and reads from
/// them, by the names of the properties. Belongs to the X11 thread.
final class DesktopProperties {
    private let display: OpaquePointer
    private let root: Window
    private lazy var properties = XProperties(display: display, utf8String: atom("UTF8_STRING"))
    private var atoms: [String: Atom] = [:]

    init(display: OpaquePointer, root: Window) {
        self.display = display
        self.root = root
    }

    func atom(_ name: String) -> Atom {
        if let atom = atoms[name] { return atom }
        let atom = XInternAtom(display, name, 0)
        atoms[name] = atom
        return atom
    }

    func name(of atom: Atom) -> String? {
        guard let name = XGetAtomName(display, atom) else { return nil }
        defer { XFree(name) }
        return String(cString: name)
    }

    // MARK: properties

    /// The numbers of a property with format 32; nil when it is absent or empty.
    func longs(of window: Window, _ property: String) -> [Int]? {
        let values = properties.readLongs(from: window, property: atom(property), type: 0, limit: 64)
        return values.isEmpty ? nil : values
    }

    /// A list of strings such as `_NET_DESKTOP_NAMES`.
    func strings(of window: Window, _ property: String) -> [String] {
        properties.readStringList(from: window, property: atom(property), limit: 4096)
    }

    func setCardinals(_ window: Window, _ property: String, _ values: [Int]) {
        properties.writeCardinals(values, to: window, property: atom(property))
    }

    func setAtoms(_ window: Window, _ property: String, _ names: [String]) {
        properties.writeAtoms(names.map(atom), to: window, property: atom(property))
    }

    // MARK: requests

    /// Goes to a workspace of a window manager without the CDE protocol.
    func goToDesktop(_ index: Int) { sendToManager("_NET_CURRENT_DESKTOP", about: root, first: index) }

    func activate(_ window: Window) {
        let fromPager = 2
        sendToManager("_NET_ACTIVE_WINDOW", about: window, first: fromPager)
    }

    private func sendToManager(_ message: String, about window: Window, first: Int) {
        properties.sendClientMessage(to: root, window: window, type: atom(message), data: (first, 0, 0, 0, 0),
                                     mask: XEventMask.substructureNotify | XEventMask.substructureRedirect)
        XFlush(display)
    }

    /// Asks dtsession for a session operation; false without a session.
    func send(_ request: SessionRequest) -> Bool {
        guard let info = longs(of: root, "_DT_SM_WINDOW_INFO"), info.count >= 2, info[1] > 0 else { return false }
        let window = Window(info[1])
        properties.sendClientMessage(to: window, window: window, type: atom("_DT_SM_WM_PROTOCOL"),
                                     data: (Int(atom(request.rawValue)), 0, 0, 0, 0))
        XFlush(display)
        return true
    }
}
