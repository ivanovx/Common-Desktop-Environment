import EDSBus
import CX11
import DtPanelCore
import MotifControls
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

extension WindowManager {
    func prepare() throws {
        try claimRootWindow()
        installSignalHandlers()
        edsBridge = try EdsWorkspaceBridge(display: display, root: root, props: props, workspaces: workspaces)
        claimSelections()
        publishSupportedAtoms()
        publishWorkspaceProperties()
        publishDesktopGeometry()
        setupFrontPanel()
        loadSession()
        adoptExistingWindows()
        updateWorkarea()
        invalidateFrontPanel()
        installConfiguredKeyBindings()
        installConfiguredButtonBindings()
        if ProcessInfo.processInfo.environment["SESSION_MANAGER"] != nil {
            sessionInterop = SessionInterop.connect(
                previousClientID: ProcessInfo.processInfo.environment["SM_CLIENT_ID"],
                onSave: { [weak self] in
                    guard let self else { return false }
                    return self.saveSession()
                },
                onDie: { [weak self] in self?.requestSignalShutdown() }
            )
        }
        notifySessionManagerReady()
    }

    func installSignalHandlers() {
        for signalNumber in [SIGILL, SIGFPE, SIGBUS, SIGSEGV] {
            _ = signal(signalNumber, reraiseFatalSignal)
        }
        #if canImport(Glibc)
        _ = signal(SIGSYS, reraiseFatalSignal)
        #endif
    }

    func claimSelections() {
        if wsmTransport.claim(.windowManager, timestamp: lastUserTime) {
            selectionOwners.insert(known.wmSelection)
        } else {
            report("failed to own selection \(known.wmSelection)")
        }
        for selection in [known.wmQuerySelection] {
            XSetSelectionOwner(display, selection, root, 0)
            if XGetSelectionOwner(display, selection) == root {
                selectionOwners.insert(selection)
            } else {
                report("failed to own selection \(selection)")
            }
        }
        createSupportingWindow()
    }

    func claimRootWindow() throws {
        startupXError = 0
        let oldHandler = XSetErrorHandler { _, error in
            if let error, startupXError == 0 {
                startupXError = error.pointee.error_code
            }
            return 0
        }
        XSelectInput(
            display,
            root,
            XEventMask.substructureRedirect | XEventMask.substructureNotify | XEventMask.propertyChange
                | XEventMask.structureNotify
        )
        XSync(display, 0)
        _ = XSetErrorHandler(oldHandler)
        if startupXError == 10 { throw WMError.anotherWindowManager }
        if startupXError != 0 { throw WMError.rootSelectionFailed(startupXError) }
        showArrowCursor()
    }

    /// The cursor of the root is an X until someone changes it, and every
    /// window without a cursor of its own shows that one.
    private func showArrowCursor() {
        let arrow = XCreateFontCursor(display, UInt32(XC_left_ptr))
        XDefineCursor(display, root, arrow)
        XFreeCursor(display, arrow)
    }

    /// EWMH hints advertised in _NET_SUPPORTED.
    static let ewmhSupported = [
        "_NET_SUPPORTED",
        "_NET_CLIENT_LIST",
        "_NET_CLIENT_LIST_STACKING",
        "_NET_ACTIVE_WINDOW",
        "_NET_WM_NAME",
        "_NET_WM_STATE",
        "_NET_WM_STATE_MAXIMIZED_VERT",
        "_NET_WM_STATE_MAXIMIZED_HORZ",
        "_NET_WM_STATE_HIDDEN",
        "_NET_WM_STATE_ABOVE",
        "_NET_WM_STATE_BELOW",
        "_NET_WM_STATE_FULLSCREEN",
        "_NET_WM_STATE_MODAL",
        "_NET_WM_STATE_DEMANDS_ATTENTION",
        "_NET_WM_STATE_SKIP_TASKBAR",
        "_NET_WM_STATE_SKIP_PAGER",
        "_NET_WM_STATE_STICKY",
        "_NET_WM_STATE_FOCUSED",
        "_NET_WM_ALLOWED_ACTIONS",
        "_NET_WM_ACTION_MOVE",
        "_NET_WM_ACTION_RESIZE",
        "_NET_WM_ACTION_MINIMIZE",
        "_NET_WM_ACTION_MAXIMIZE_HORZ",
        "_NET_WM_ACTION_MAXIMIZE_VERT",
        "_NET_WM_ACTION_FULLSCREEN",
        "_NET_WM_ACTION_CHANGE_DESKTOP",
        "_NET_WM_ACTION_ABOVE",
        "_NET_WM_ACTION_BELOW",
        "_NET_WM_ACTION_STICK",
        "_NET_WM_ACTION_CLOSE",
        "_NET_CLOSE_WINDOW",
        "_NET_RESTACK_WINDOW",
        "_NET_MOVERESIZE_WINDOW",
        "_NET_WM_MOVERESIZE",
        "_NET_REQUEST_FRAME_EXTENTS",
        "_NET_FRAME_EXTENTS",
        "_NET_WM_PING",
        "_NET_WM_SYNC_REQUEST",
        "_NET_WM_SYNC_REQUEST_COUNTER",
        "_NET_WM_VISIBLE_NAME",
        "_NET_WM_VISIBLE_ICON_NAME",
        "_NET_WM_ICON",
        "_NET_SUPPORTING_WM_CHECK",
        "_NET_NUMBER_OF_DESKTOPS",
        "_NET_DESKTOP_NAMES",
        "_NET_CURRENT_DESKTOP",
        "_NET_DESKTOP_GEOMETRY",
        "_NET_DESKTOP_VIEWPORT",
        "_NET_SHOWING_DESKTOP",
        "_NET_WM_DESKTOP",
        "_NET_WM_WINDOW_TYPE",
        "_NET_WM_WINDOW_TYPE_NORMAL",
        "_NET_WM_WINDOW_TYPE_DIALOG",
        "_NET_WM_WINDOW_TYPE_UTILITY",
        "_NET_WM_WINDOW_TYPE_TOOLBAR",
        "_NET_WM_WINDOW_TYPE_MENU",
        "_NET_WM_WINDOW_TYPE_SPLASH",
        "_NET_WM_WINDOW_TYPE_NOTIFICATION",
        "_NET_WM_WINDOW_TYPE_DOCK",
        "_NET_WM_WINDOW_TYPE_DESKTOP",
        "_NET_WM_STRUT",
        "_NET_WM_STRUT_PARTIAL",
        "_NET_WORKAREA",
        "_NET_DESKTOP_LAYOUT",
        "_NET_WM_USER_TIME",
        "_NET_WM_USER_TIME_WINDOW",
        "_NET_WM_WINDOW_TYPE_DROPDOWN_MENU",
        "_NET_WM_WINDOW_TYPE_POPUP_MENU",
        "_NET_WM_WINDOW_TYPE_TOOLTIP",
        "_NET_WM_WINDOW_TYPE_COMBO",
        "_NET_WM_WINDOW_TYPE_DND",
        // Client-side decorations: the invisible shadow around GTK windows
        // that draw their own frame, left out when maximizing.
        "_GTK_FRAME_EXTENTS",
    ]

    /// Atoms used but not advertised.
    static let extendedAtomNames = [
        "_NET_WM_PID",
        "_NET_WM_STATE_SHADED",
        "_MOTIF_WM_MESSAGES",
        "WM_CLASS",
        "_DT_WORKSPACE_PRESENCE",
    ]

    func publishSupportedAtoms() {
        props.writeAtoms(Self.ewmhSupported.map { atoms[$0] }, to: root, property: known.netSupported)
        XFlush(display)
    }
}
