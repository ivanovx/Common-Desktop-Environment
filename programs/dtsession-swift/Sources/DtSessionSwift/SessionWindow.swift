// The session manager's window and the X messages it receives (C SmGlobals.c
// InitSMGlobals, SmProtocol.c InitProtocol, SmCommun.c ProcessEvent,
// ProcessClientMessage, ProcessPropertyNotify). It replaces the former C
// bridge DtsessionX11Bridge.c.
//
// dtwm finds the window through _DT_SM_WINDOW_INFO on the root and sends
// _DT_SM_WM_PROTOCOL messages (_DT_WM_READY, _DT_WM_EXIT_SESSION,
// _DT_WM_LOCK_DISPLAY, _DT_WM_WINDOW_ACK). dtstyle reads _DT_SM_STATE_INFO
// and _DT_SM_SAVER_INFO from it, changes them (with a client message of the
// same name), puts its _DT_SM_*_INFO properties on it, and sends
// _DT_SM_STM_PROTOCOL (_DT_SM_SAVE_TO_HOME, _DT_SM_RESTORE_DEFAULT).

import Dispatch
import DtsessionX11
import Foundation

/// `SmStateInfo` (DtSvc SessionP.h), the 13 CARDINALs of _DT_SM_STATE_INFO.
struct SessionStateInfo: Equatable {
    struct Flags: OptionSet {
        let rawValue: UInt
        static let start = Flags(rawValue: 1 << 0)
        static let confirm = Flags(rawValue: 1 << 1)
        static let compat = Flags(rawValue: 1 << 2)
        static let send = Flags(rawValue: 1 << 3)
        static let cover = Flags(rawValue: 1 << 4)
        static let lockOnTimeout = Flags(rawValue: 1 << 5)
        static let lockOnTimeoutStatus = Flags(rawValue: 1 << 6)
        static let cycleTimeout = Flags(rawValue: 1 << 7)
        static let lockTimeout = Flags(rawValue: 1 << 8)
        static let saverTimeout = Flags(rawValue: 1 << 9)
        static let random = Flags(rawValue: 1 << 10)
        static let displaySpecific = Flags(rawValue: 1 << 11)
        static let all: Flags = [.start, .confirm, .compat, .send, .cover, .lockOnTimeout,
                                 .lockOnTimeoutStatus, .cycleTimeout,
                                 .lockTimeout, .saverTimeout, .random, .displaySpecific]
    }

    var flags: Flags = .all
    var startState = 0
    var confirmMode = 0
    var compatMode = false
    var sendSettings = false
    var coverScreen = false
    var lockOnTimeout = false
    var lockOnTimeoutStatus = false
    var cycleTimeout = 0
    var lockTimeout = 0
    var saverTimeout = 0
    var random = false
    var displaySpecific = false

    var cardinals: [UInt] {
        [flags.rawValue, UInt(startState), UInt(confirmMode), compatMode ? 1 : 0, sendSettings ? 1 : 0,
         coverScreen ? 1 : 0, lockOnTimeout ? 1 : 0, lockOnTimeoutStatus ? 1 : 0,
         UInt(bitPattern: cycleTimeout), UInt(bitPattern: lockTimeout), UInt(bitPattern: saverTimeout),
         random ? 1 : 0, displaySpecific ? 1 : 0]
    }

    init() {}

    init?(_ values: [UInt]) {
        guard values.count >= 13 else { return nil }
        func signed(_ value: UInt) -> Int { Int(Int32(truncatingIfNeeded: value)) }
        flags = Flags(rawValue: values[0])
        startState = signed(values[1])
        confirmMode = signed(values[2])
        compatMode = values[3] != 0
        sendSettings = values[4] != 0
        coverScreen = values[5] != 0
        lockOnTimeout = values[6] != 0
        lockOnTimeoutStatus = values[7] != 0
        cycleTimeout = signed(values[8])
        lockTimeout = signed(values[9])
        saverTimeout = signed(values[10])
        random = values[11] != 0
        displaySpecific = values[12] != 0
    }
}

enum SessionWindowEvent {
    case windowManagerReady
    case exitSession
    case lockDisplay
    case windowAcknowledged
    /// dtstyle: save the session as home; the start state and confirmation
    /// to use for it.
    case saveToHome(startState: Int, confirmMode: Int)
    /// dtstyle: the given _DT_SM_*_INFO is back to its default.
    case restoreDefault(CustomizedSettings)
    /// dtstyle changed _DT_SM_STATE_INFO; `flags` says which fields.
    case stateChanged(SessionStateInfo, flags: SessionStateInfo.Flags)
    case saverListChanged(String)
    /// A _DT_SM_*_INFO property got a new value.
    case settingsChanged(CustomizedSettings)
}

final class SessionWindow {
    let display: OpaquePointer
    let window: Window
    private let root: Window
    private let queue = DispatchQueue(label: "dtsession-swift.session-window")
    private var source: DispatchSourceRead?
    private var handler: ((SessionWindowEvent) -> Void)?
    private var sessionManagerValue: String?
    private var closed = false

    private let windowInfo, wmProtocol, wmReady, wmExitSession, wmLockDisplay, wmWindowAck: Atom
    private let stmProtocol, saveToHome, restoreDefault, stateInfo, saverInfo: Atom
    private let screenInfo, audioInfo, keyboardInfo, fontInfo, pointerInfo, preeditInfo: Atom
    private let sessionManager: Atom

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
        func atom(_ name: String) -> Atom { XInternAtom(display, name, 0) }
        windowInfo = atom("_DT_SM_WINDOW_INFO")
        wmProtocol = atom("_DT_SM_WM_PROTOCOL")
        wmReady = atom("_DT_WM_READY")
        wmExitSession = atom("_DT_WM_EXIT_SESSION")
        wmLockDisplay = atom("_DT_WM_LOCK_DISPLAY")
        wmWindowAck = atom("_DT_WM_WINDOW_ACK")
        stmProtocol = atom("_DT_SM_STM_PROTOCOL")
        saveToHome = atom("_DT_SM_SAVE_TO_HOME")
        restoreDefault = atom("_DT_SM_RESTORE_DEFAULT")
        stateInfo = atom("_DT_SM_STATE_INFO")
        saverInfo = atom("_DT_SM_SAVER_INFO")
        screenInfo = atom("_DT_SM_SCREEN_INFO")
        audioInfo = atom("_DT_SM_AUDIO_INFO")
        keyboardInfo = atom("_DT_SM_KEYBOARD_INFO")
        fontInfo = atom("_DT_SM_FONT_INFO")
        pointerInfo = atom("_DT_SM_POINTER_INFO")
        preeditInfo = atom("_DT_SM_PREEDIT_INFO")
        sessionManager = atom("SESSION_MANAGER")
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
        queue.sync {
            WindowProperty.setString(display, root, sessionManager, networkIDs)
            sessionManagerValue = networkIDs
            XFlush(display)
        }
    }

    /// `_DtSetSmState` with all fields, then the notice C sends with it.
    func setState(_ state: SessionStateInfo) {
        queue.sync {
            WindowProperty.setCardinals(display, window, stateInfo, state.cardinals)
            XFlush(display)
        }
    }

    /// `_DtSetSmSaver`.
    func setSaverList(_ list: String) {
        queue.sync {
            WindowProperty.setString(display, window, saverInfo, list)
            XFlush(display)
        }
    }

    // MARK: - events

    /// Delivers every event to `handler` on the window's queue.
    func startMonitoring(_ handler: @escaping (SessionWindowEvent) -> Void) {
        queue.sync {
            self.handler = handler
            let source = DispatchSource.makeReadSource(fileDescriptor: XConnectionNumber(display), queue: queue)
            source.setEventHandler { [weak self] in self?.drain() }
            self.source = source
            source.resume()
            drain()
        }
    }

    private func drain() {
        guard !closed else { return }
        while XPending(display) > 0 {
            var event = XEvent()
            XNextEvent(display, &event)
            for decoded in decode(&event) { handler?(decoded) }
        }
    }

    private func decode(_ event: inout XEvent) -> [SessionWindowEvent] {
        switch event.type {
        case ClientMessage:
            let message = event.xclient
            guard message.window == window, message.format == 32 else { return [] }
            let data = withUnsafeBytes(of: message.data) { Array($0.bindMemory(to: Int.self)) }
            let first = Atom(UInt(bitPattern: data[0]))
            if message.message_type == wmProtocol {
                switch first {
                case wmReady: return [.windowManagerReady]
                case wmExitSession: return [.exitSession]
                case wmLockDisplay: return [.lockDisplay]
                case wmWindowAck: return [.windowAcknowledged]
                default: return []
                }
            }
            if message.message_type == stmProtocol {
                if first == saveToHome { return [.saveToHome(startState: data[1], confirmMode: data[2])] }
                if first == restoreDefault, let which = customized(for: Atom(UInt(bitPattern: data[1]))) {
                    return [.restoreDefault(which)]
                }
                return []
            }
            if message.message_type == stateInfo {
                let flags = SessionStateInfo.Flags(rawValue: UInt(bitPattern: data[0]))
                guard let values = WindowProperty.cardinals(display, window, stateInfo, count: 13),
                      let state = SessionStateInfo(values) else { return [] }
                return [.stateChanged(state, flags: flags)]
            }
            if message.message_type == saverInfo {
                guard let list = WindowProperty.string(display, window, saverInfo) else { return [] }
                return [.saverListChanged(list)]
            }
            return []
        case PropertyNotify:
            let notice = event.xproperty
            guard notice.window == window, notice.state == PropertyNewValue,
                  let which = customized(for: notice.atom) else { return [] }
            return [.settingsChanged(which)]
        default:
            return []
        }
    }

    /// The setting a _DT_SM_*_INFO property carries (`ProcessPropertyNotify`).
    private func customized(for atom: Atom) -> CustomizedSettings? {
        switch atom {
        case screenInfo: return .screenSaver
        case audioInfo: return .audio
        case keyboardInfo: return .keyboard
        case fontInfo: return .font
        case preeditInfo: return .preedit
        case pointerInfo: return [.pointer, .doubleClick]
        default: return nil
        }
    }

    // MARK: - closing

    /// Takes back what was announced on the root, if it is still ours.
    func close() {
        queue.sync {
            guard !closed else { return }
            closed = true
            source?.cancel()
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
