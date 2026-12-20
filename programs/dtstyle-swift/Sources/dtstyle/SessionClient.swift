// The Style Manager's end of the protocol with the session manager
// (Protocol.c, DtSvc SessionM.c). dtsession's SessionWindow is the other end.

import CX11
import DtStyleCore
import DtSvcCore
import MotifX11

final class SessionClient {
    /// A property on the window of the session manager that tells it what
    /// to save.
    enum Setting: String {
        case pointer = "_DT_SM_POINTER_INFO", font = "_DT_SM_FONT_INFO", bell = "_DT_SM_AUDIO_INFO"
        case keyboard = "_DT_SM_KEYBOARD_INFO", screen = "_DT_SM_SCREEN_INFO"
    }

    private let display: OpaquePointer, root: Window
    private let properties: XProperties
    private let atoms: AtomTable

    init(display: OpaquePointer, root: Window) {
        self.display = display
        self.root = root
        atoms = AtomTable(display: display, names: [
            "_DT_SM_WINDOW_INFO", "_DT_SM_STATE_INFO", "_DT_SM_SAVER_INFO", "_DT_SM_STM_PROTOCOL", "_DT_SM_SAVE_TO_HOME",
            "_DT_SM_RESTORE_DEFAULT", "UTF8_STRING", Setting.pointer.rawValue, Setting.font.rawValue, Setting.bell.rawValue,
            Setting.keyboard.rawValue, Setting.screen.rawValue,
        ])
        properties = XProperties(display: display, utf8String: atoms["UTF8_STRING"])
    }

    /// Nil without a session manager.
    private var window: Window? {
        let info = properties.readLongs(from: root, property: atoms["_DT_SM_WINDOW_INFO"], type: 0, limit: 2)
        return info.count == 2 && info[1] != 0 ? Window(info[1]) : nil
    }

    /// Asked each time: the session manager changes it too.
    var state: SessionStateInfo? {
        guard let window else { return nil }
        return SessionStateInfo(properties.readLongs(from: window, property: atoms["_DT_SM_STATE_INFO"], type: 0, limit: 13).map { UInt($0) })
    }

    /// `_DtSetSmState`: the whole state, and a message that says which part is new.
    func change(_ flags: SessionStateInfo.Flags, _ body: (inout SessionStateInfo) -> Void) {
        guard let window, var state else { return }
        body(&state)
        state.flags = flags
        let property = atoms["_DT_SM_STATE_INFO"]
        properties.writeLongs(state.cardinals.map { Int(bitPattern: $0) }, to: window, property: property, type: property)
        send(to: window, property, Int(flags.rawValue))
    }

    /// The actions of the savers.
    var savers: [String] {
        get {
            window.flatMap { properties.readString(from: $0, property: atoms["_DT_SM_SAVER_INFO"]) }?
                .split(separator: " ").map(String.init) ?? []
        }
        set {
            guard let window else { return }
            write(newValue.joined(separator: " "), to: window, atoms["_DT_SM_SAVER_INFO"])
            send(to: window, atoms["_DT_SM_SAVER_INFO"], 0)
        }
    }

    /// Settings of the X server belong to the session only when it asks for them.
    private var settingsWindow: Window? { state?.sendSettings == true ? window : nil }

    func set(_ setting: Setting, _ values: [Int]) {
        guard let window = settingsWindow else { return }
        let property = atoms[setting.rawValue]
        properties.writeLongs(values, to: window, property: property, type: property)
    }

    func set(_ setting: Setting, _ text: String) {
        if let window = settingsWindow { write(text, to: window, atoms[setting.rawValue]) }
    }

    /// The session shall not set this any more.
    func restoreDefault(_ setting: Setting) {
        guard let window = settingsWindow else { return }
        let property = atoms[setting.rawValue]
        XDeleteProperty(display, window, property)
        send(to: window, atoms["_DT_SM_STM_PROTOCOL"], Int(atoms["_DT_SM_RESTORE_DEFAULT"]), Int(property))
    }

    /// `SmSaveHomeSession`.
    func saveToHome(startState: Int, confirmMode: Int) {
        guard let window else { return }
        send(to: window, atoms["_DT_SM_STM_PROTOCOL"], Int(atoms["_DT_SM_SAVE_TO_HOME"]), startState, confirmMode)
    }

    private func write(_ text: String, to window: Window, _ property: Atom) {
        let bytes = Array(text.utf8) + [0], replace: Int32 = 0
        XChangeProperty(display, window, property, XPredefinedAtom.string, 8, replace, bytes, Int32(bytes.count))
        XFlush(display)
    }

    private func send(to window: Window, _ type: Atom, _ first: Int, _ second: Int = 0, _ third: Int = 0) {
        properties.sendClientMessage(to: window, window: window, type: type, data: (first, second, third, 0, 0))
        XFlush(display)
    }
}
