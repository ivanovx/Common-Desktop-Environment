// The session manager's window and the X messages it receives (C
// SmProtocol.c, SmCommun.c).
//
// dtwm finds the window through _DT_SM_WINDOW_INFO on the root and sends
// _DT_SM_WM_PROTOCOL messages (_DT_WM_READY, _DT_WM_EXIT_SESSION,
// _DT_WM_LOCK_DISPLAY, _DT_WM_WINDOW_ACK). dtstyle reads _DT_SM_STATE_INFO
// and _DT_SM_SAVER_INFO from it, changes them (with a client message of the
// same name), puts its _DT_SM_*_INFO properties on it, and sends
// _DT_SM_STM_PROTOCOL (_DT_SM_SAVE_TO_HOME, _DT_SM_RESTORE_DEFAULT).

import EDSWork
import DtSvcCore
import CX11
import Foundation
import MotifX11

final class SessionWindow {
    let display: OpaquePointer
    let window: Window
    private let root: Window
    private let loop = SerialLoop()
    private var source: SerialLoop.Token?
    private var handler: ((SessionWindowEvent) -> Void)?
    private var sessionManagerValue: String?
    private var closed = false

    /// The screen saver and the lock; nil when the server has no saver.
    let idle: IdleScreen?

    private static let events: [String: SessionWindowEvent] = [
        "_DT_WM_READY": .windowManagerReady, "_DT_WM_EXIT_SESSION": .exitSession,
        "_DT_WM_LOCK_DISPLAY": .lockDisplay, "_DT_WM_WINDOW_ACK": .windowAcknowledged,
    ]
    /// The settings that the Style Manager puts on the window.
    private static let settings: [String: CustomizedSettings] = [
        "_DT_SM_SCREEN_INFO": .screenSaver, "_DT_SM_AUDIO_INFO": .audio, "_DT_SM_KEYBOARD_INFO": .keyboard,
        "_DT_SM_FONT_INFO": .font, "_DT_SM_PREEDIT_INFO": .preedit, "_DT_SM_POINTER_INFO": [.pointer, .doubleClick],
    ]
    private let windowInfo, wmProtocol, stmProtocol, saveToHome, restoreDefault, stateInfo, saverInfo, sessionManager: Atom
    private let events: [Atom: SessionWindowEvent]
    private let settings: [Atom: CustomizedSettings]

    /// Opens the window's own connection, makes the window and announces it
    /// with _DT_SM_WINDOW_INFO (flags, window).
    init?(displayName: String) {
        XInitThreads()
        guard let display = XOpenDisplay(displayName) else { return nil }
        self.display = display
        root = XDefaultRootWindow(display)
        var attributes = XSetWindowAttributes()
        attributes.override_redirect = 1
        attributes.event_mask = Int(PropertyChangeMask)
        window = XCreateWindow(display, root, -1, -1, 1, 1, 0, 0, UInt32(InputOnly), nil,
                               UInt(CWOverrideRedirect | CWEventMask), &attributes)
        let own = ["_DT_SM_WINDOW_INFO", "_DT_SM_WM_PROTOCOL", "_DT_SM_STM_PROTOCOL", "_DT_SM_SAVE_TO_HOME", "_DT_SM_RESTORE_DEFAULT",
                   "_DT_SM_STATE_INFO", "_DT_SM_SAVER_INFO", "SESSION_MANAGER"]
        let atoms = AtomTable(display: display, names: own + Self.events.keys + Self.settings.keys)
        (windowInfo, wmProtocol, stmProtocol, saveToHome) = (atoms[own[0]], atoms[own[1]], atoms[own[2]], atoms[own[3]])
        (restoreDefault, stateInfo, saverInfo, sessionManager) = (atoms[own[4]], atoms[own[5]], atoms[own[6]], atoms[own[7]])
        events = Dictionary(uniqueKeysWithValues: Self.events.map { (atoms[$0], $1) })
        settings = Dictionary(uniqueKeysWithValues: Self.settings.map { (atoms[$0], $1) })
        idle = IdleScreen(display: display, loop: loop)
        // WM_CLASS "dtsession": the proxy client scan leaves this window out.
        var hint = XClassHint()
        "dtsession".withCString { name in
            "Dtsession".withCString { className in
                hint.res_name = UnsafeMutablePointer(mutating: name)
                hint.res_class = UnsafeMutablePointer(mutating: className)
                XSetClassHint(display, window, &hint)
            }
        }
        WindowProperty.setCardinals(display, root, windowInfo, [0, UInt(window)])
        XFlush(display)
    }

    deinit { close() }

    // MARK: - properties for the other programs

    /// `SESSION_MANAGER` on the root, for clients started outside dtsession.
    func setSessionManager(_ networkIDs: String) {
        loop.sync {
            WindowProperty.setString(display, root, sessionManager, networkIDs)
            sessionManagerValue = networkIDs
            XFlush(display)
        }
    }

    /// `_DtSetSmState` with all fields, then the notice C sends with it.
    func setState(_ state: SessionStateInfo) {
        loop.sync {
            WindowProperty.setCardinals(display, window, stateInfo, state.cardinals)
            XFlush(display)
        }
    }

    /// `_DtSetSmSaver`.
    func setSaverList(_ list: String) {
        loop.sync {
            WindowProperty.setString(display, window, saverInfo, list)
            XFlush(display)
        }
    }

    // MARK: - events

    /// Delivers every event to `handler` in the window's loop.
    func startMonitoring(_ handler: @escaping (SessionWindowEvent) -> Void) {
        loop.sync {
            self.handler = handler
            source = loop.onRead(XConnectionNumber(display)) { [weak self] in self?.drain() }
            drain()
        }
    }

    private func drain() {
        guard !closed else { return }
        while XPending(display) > 0 {
            var event = XEvent()
            XNextEvent(display, &event)
            if idle?.handle(&event) == true { continue }
            if let event = decode(&event) { handler?(event) }
        }
    }

    private func decode(_ event: inout XEvent) -> SessionWindowEvent? {
        switch event.type {
        case ClientMessage:
            let message = event.xclient
            guard message.window == window, message.format == 32 else { return nil }
            return decode(message.message_type, message.data.l)
        case PropertyNotify:
            let notice = event.xproperty
            guard notice.window == window, notice.state == PropertyNewValue else { return nil }
            return settings[notice.atom].map { .settingsChanged($0) }
        default:
            return nil
        }
    }

    private func decode(_ type: Atom, _ data: (Int, Int, Int, Int, Int)) -> SessionWindowEvent? {
        let first = Atom(bitPattern: data.0)
        switch type {
        case wmProtocol: return events[first]
        case stmProtocol where first == saveToHome: return .saveToHome(startState: data.1, confirmMode: data.2)
        case stmProtocol where first == restoreDefault: return settings[Atom(bitPattern: data.1)].map { .restoreDefault($0) }
        case stateInfo:
            return WindowProperty.cardinals(display, window, stateInfo, count: 13).flatMap(SessionStateInfo.init)
                .map { .stateChanged($0, flags: SessionStateInfo.Flags(rawValue: UInt(bitPattern: data.0))) }
        case saverInfo: return WindowProperty.string(display, window, saverInfo).map { .saverListChanged($0) }
        default: return nil
        }
    }

    // MARK: - closing

    /// Takes back what was announced on the root, if it is still ours.
    func close() {
        loop.sync {
            guard !closed else { return }
            closed = true
            if let source { loop.cancel(source) }
            source = nil
            if let values = WindowProperty.cardinals(display, root, windowInfo, count: 2),
               values.count >= 2, values[1] == UInt(window) {
                XDeleteProperty(display, root, windowInfo)
            }
            if let value = sessionManagerValue,
               WindowProperty.string(display, root, sessionManager) == value {
                XDeleteProperty(display, root, sessionManager)
            }
            XDestroyWindow(display, window)
            XCloseDisplay(display)
        }
    }
}
