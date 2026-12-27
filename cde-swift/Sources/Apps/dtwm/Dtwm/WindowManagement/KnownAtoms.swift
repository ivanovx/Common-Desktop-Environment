import MotifX11
import CX11

/// The atoms of ICCCM, EWMH, Motif and CDE that the window manager uses.
struct KnownAtoms {
    let wmProtocols: Atom
    let wmDeleteWindow: Atom
    let wmTakeFocus: Atom
    let wmChangeState: Atom
    let wmSaveYourself: Atom
    let signalShutdown: Atom
    let wmState: Atom
    let netSupported: Atom
    let netClientList: Atom
    let netClientListStacking: Atom
    let netActiveWindow: Atom
    let netWmName: Atom
    let utf8String: Atom
    let netWmState: Atom
    let netWmStateMaximizedVert: Atom
    let netWmStateMaximizedHorz: Atom
    let netWmStateHidden: Atom
    let netWmStateAbove: Atom
    let netWmStateBelow: Atom
    let netWmStateFullscreen: Atom
    let netWmStateDemandsAttention: Atom
    let netWmStateModal: Atom
    let netWmStateSkipTaskbar: Atom
    let netWmAllowedActions: Atom
    let netWmActionMove: Atom
    let netWmActionResize: Atom
    let netWmActionMinimize: Atom
    let netWmActionMaximizeHorz: Atom
    let netWmActionMaximizeVert: Atom
    let netWmActionClose: Atom
    let netCloseWindow: Atom
    let netRestackWindow: Atom
    let netMoveresizeWindow: Atom
    let netRequestFrameExtents: Atom
    let netFrameExtents: Atom
    let netWmPing: Atom
    let netWmVisibleName: Atom
    let netWmVisibleIconName: Atom
    let netSupportingWmCheck: Atom
    let targets: Atom
    let multiple: Atom
    let timestampAtom: Atom
    let atomPair: Atom
    let wmNormalHints: Atom
    let wmTransientFor: Atom
    let wmHints: Atom
    let wmColormapWindows: Atom
    let motifWmHints: Atom
    let motifWmMessages: Atom
    let motifWmOffset: Atom
    let wmClientId: Atom
    let wmCommand: Atom
    let smClientId: Atom
    let dtSmWindowInfo: Atom
    let dtSmWmProtocol: Atom
    let dtWmReady: Atom
    let dtWmExitSession: Atom
    let dtWmLockDisplay: Atom
    let motifWmDefineCommand: Atom
    let motifWmIncludeCommand: Atom
    let motifWmRemoveCommand: Atom
    let motifWmEnableCommand: Atom
    let motifWmDisableCommand: Atom
    let motifWmRenameCommand: Atom
    let motifWmInvokeCommand: Atom
    let motifWmRequestCommand: Atom
    let dtWorkspaceHints: Atom
    let dtWorkspacePresence: Atom
    let wmSelection: Atom
    let wmQuerySelection: Atom
    let netNumberOfDesktops: Atom
    let netDesktopNames: Atom
    let netCurrentDesktop: Atom
    let netWmDesktop: Atom
    let netWmWindowType: Atom
    let netWmWindowTypeDock: Atom
    let netWmWindowTypeDesktop: Atom
    let netWmStrut: Atom
    let netWmStrutPartial: Atom
    let netWorkarea: Atom

    init(_ atoms: AtomTable, screen: Int32) {
        wmProtocols = atoms["WM_PROTOCOLS"]
        wmDeleteWindow = atoms["WM_DELETE_WINDOW"]
        wmTakeFocus = atoms["WM_TAKE_FOCUS"]
        wmChangeState = atoms["WM_CHANGE_STATE"]
        wmSaveYourself = atoms["WM_SAVE_YOURSELF"]
        signalShutdown = atoms["_DTWM_SWIFT_SIGNAL_SHUTDOWN"]
        wmState = atoms["WM_STATE"]
        netSupported = atoms["_NET_SUPPORTED"]
        netClientList = atoms["_NET_CLIENT_LIST"]
        netClientListStacking = atoms["_NET_CLIENT_LIST_STACKING"]
        netActiveWindow = atoms["_NET_ACTIVE_WINDOW"]
        netWmName = atoms["_NET_WM_NAME"]
        utf8String = atoms["UTF8_STRING"]
        netWmState = atoms["_NET_WM_STATE"]
        netWmStateMaximizedVert = atoms["_NET_WM_STATE_MAXIMIZED_VERT"]
        netWmStateMaximizedHorz = atoms["_NET_WM_STATE_MAXIMIZED_HORZ"]
        netWmStateHidden = atoms["_NET_WM_STATE_HIDDEN"]
        netWmStateAbove = atoms["_NET_WM_STATE_ABOVE"]
        netWmStateBelow = atoms["_NET_WM_STATE_BELOW"]
        netWmStateFullscreen = atoms["_NET_WM_STATE_FULLSCREEN"]
        netWmStateDemandsAttention = atoms["_NET_WM_STATE_DEMANDS_ATTENTION"]
        netWmStateModal = atoms["_NET_WM_STATE_MODAL"]
        netWmStateSkipTaskbar = atoms["_NET_WM_STATE_SKIP_TASKBAR"]
        netWmAllowedActions = atoms["_NET_WM_ALLOWED_ACTIONS"]
        netWmActionMove = atoms["_NET_WM_ACTION_MOVE"]
        netWmActionResize = atoms["_NET_WM_ACTION_RESIZE"]
        netWmActionMinimize = atoms["_NET_WM_ACTION_MINIMIZE"]
        netWmActionMaximizeHorz = atoms["_NET_WM_ACTION_MAXIMIZE_HORZ"]
        netWmActionMaximizeVert = atoms["_NET_WM_ACTION_MAXIMIZE_VERT"]
        netWmActionClose = atoms["_NET_WM_ACTION_CLOSE"]
        netCloseWindow = atoms["_NET_CLOSE_WINDOW"]
        netRestackWindow = atoms["_NET_RESTACK_WINDOW"]
        netMoveresizeWindow = atoms["_NET_MOVERESIZE_WINDOW"]
        netRequestFrameExtents = atoms["_NET_REQUEST_FRAME_EXTENTS"]
        netFrameExtents = atoms["_NET_FRAME_EXTENTS"]
        netWmPing = atoms["_NET_WM_PING"]
        netWmVisibleName = atoms["_NET_WM_VISIBLE_NAME"]
        netWmVisibleIconName = atoms["_NET_WM_VISIBLE_ICON_NAME"]
        netSupportingWmCheck = atoms["_NET_SUPPORTING_WM_CHECK"]
        targets = atoms["TARGETS"]
        multiple = atoms["MULTIPLE"]
        timestampAtom = atoms["TIMESTAMP"]
        atomPair = atoms["ATOM_PAIR"]
        wmNormalHints = atoms["WM_NORMAL_HINTS"]
        wmTransientFor = atoms["WM_TRANSIENT_FOR"]
        wmHints = atoms["WM_HINTS"]
        wmColormapWindows = atoms["WM_COLORMAP_WINDOWS"]
        motifWmHints = atoms["_MOTIF_WM_HINTS"]
        motifWmMessages = atoms["_MOTIF_WM_MESSAGES"]
        motifWmOffset = atoms["_MOTIF_WM_OFFSET"]
        wmClientId = atoms["WM_CLIENT_ID"]
        wmCommand = atoms["WM_COMMAND"]
        smClientId = atoms["SM_CLIENT_ID"]
        dtSmWindowInfo = atoms["_DT_SM_WINDOW_INFO"]
        dtSmWmProtocol = atoms["_DT_SM_WM_PROTOCOL"]
        dtWmReady = atoms["_DT_WM_READY"]
        dtWmExitSession = atoms["_DT_WM_EXIT_SESSION"]
        dtWmLockDisplay = atoms["_DT_WM_LOCK_DISPLAY"]
        motifWmDefineCommand = atoms["_MOTIF_WM_DEFINE_COMMAND"]
        motifWmIncludeCommand = atoms["_MOTIF_WM_INCLUDE_COMMAND"]
        motifWmRemoveCommand = atoms["_MOTIF_WM_REMOVE_COMMAND"]
        motifWmEnableCommand = atoms["_MOTIF_WM_ENABLE_COMMAND"]
        motifWmDisableCommand = atoms["_MOTIF_WM_DISABLE_COMMAND"]
        motifWmRenameCommand = atoms["_MOTIF_WM_RENAME_COMMAND"]
        motifWmInvokeCommand = atoms["_MOTIF_WM_INVOKE_COMMAND"]
        motifWmRequestCommand = atoms["_MOTIF_WM_REQUEST_COMMAND"]
        dtWorkspaceHints = atoms["_DT_WORKSPACE_HINTS"]
        dtWorkspacePresence = atoms["_DT_WORKSPACE_PRESENCE"]
        wmSelection = atoms["WM_S\(screen)"]
        wmQuerySelection = atoms["_MOTIF_WM_QUERY_\(screen)"]
        netNumberOfDesktops = atoms["_NET_NUMBER_OF_DESKTOPS"]
        netDesktopNames = atoms["_NET_DESKTOP_NAMES"]
        netCurrentDesktop = atoms["_NET_CURRENT_DESKTOP"]
        netWmDesktop = atoms["_NET_WM_DESKTOP"]
        netWmWindowType = atoms["_NET_WM_WINDOW_TYPE"]
        netWmWindowTypeDock = atoms["_NET_WM_WINDOW_TYPE_DOCK"]
        netWmWindowTypeDesktop = atoms["_NET_WM_WINDOW_TYPE_DESKTOP"]
        netWmStrut = atoms["_NET_WM_STRUT"]
        netWmStrutPartial = atoms["_NET_WM_STRUT_PARTIAL"]
        netWorkarea = atoms["_NET_WORKAREA"]
    }

    /// Every atom the WM uses, interned in one round trip at startup.
    static func names(screen: Int32) -> [String] {
        [
            "WM_PROTOCOLS",
            "WM_DELETE_WINDOW",
            "WM_TAKE_FOCUS",
            "WM_CHANGE_STATE",
            "WM_SAVE_YOURSELF",
            "_DTWM_SWIFT_SIGNAL_SHUTDOWN",
            "WM_STATE",
            "_NET_SUPPORTED",
            "_NET_CLIENT_LIST",
            "_NET_CLIENT_LIST_STACKING",
            "_NET_ACTIVE_WINDOW",
            "_NET_WM_NAME",
            "UTF8_STRING",
            "_NET_WM_STATE",
            "_NET_WM_STATE_MAXIMIZED_VERT",
            "_NET_WM_STATE_MAXIMIZED_HORZ",
            "_NET_WM_STATE_HIDDEN",
            "_NET_WM_STATE_ABOVE",
            "_NET_WM_STATE_BELOW",
            "_NET_WM_STATE_FULLSCREEN",
            "_NET_WM_STATE_DEMANDS_ATTENTION",
            "_NET_WM_STATE_MODAL",
            "_NET_WM_STATE_SKIP_TASKBAR",
            "_NET_WM_ALLOWED_ACTIONS",
            "_NET_WM_ACTION_MOVE",
            "_NET_WM_ACTION_RESIZE",
            "_NET_WM_ACTION_MINIMIZE",
            "_NET_WM_ACTION_MAXIMIZE_HORZ",
            "_NET_WM_ACTION_MAXIMIZE_VERT",
            "_NET_WM_ACTION_CLOSE",
            "_NET_CLOSE_WINDOW",
            "_NET_RESTACK_WINDOW",
            "_NET_MOVERESIZE_WINDOW",
            "_NET_REQUEST_FRAME_EXTENTS",
            "_NET_FRAME_EXTENTS",
            "_NET_WM_PING",
            "_NET_WM_VISIBLE_NAME",
            "_NET_WM_VISIBLE_ICON_NAME",
            "_NET_SUPPORTING_WM_CHECK",
            "TARGETS",
            "MULTIPLE",
            "TIMESTAMP",
            "ATOM_PAIR",
            "WM_NORMAL_HINTS",
            "WM_TRANSIENT_FOR",
            "WM_HINTS",
            "WM_COLORMAP_WINDOWS",
            "_MOTIF_WM_HINTS",
            "_MOTIF_WM_MESSAGES",
            "_MOTIF_WM_OFFSET",
            "WM_CLIENT_ID",
            "WM_COMMAND",
            "SM_CLIENT_ID",
            "_DT_SM_WINDOW_INFO",
            "_DT_SM_WM_PROTOCOL",
            "_DT_WM_READY",
            "_DT_WM_EXIT_SESSION",
            "_DT_WM_LOCK_DISPLAY",
            "_MOTIF_WM_DEFINE_COMMAND",
            "_MOTIF_WM_INCLUDE_COMMAND",
            "_MOTIF_WM_REMOVE_COMMAND",
            "_MOTIF_WM_ENABLE_COMMAND",
            "_MOTIF_WM_DISABLE_COMMAND",
            "_MOTIF_WM_RENAME_COMMAND",
            "_MOTIF_WM_INVOKE_COMMAND",
            "_MOTIF_WM_REQUEST_COMMAND",
            "_DT_WORKSPACE_HINTS",
            "_DT_WORKSPACE_PRESENCE",
            "WM_S\(screen)",
            "_MOTIF_WM_QUERY_\(screen)",
            "_NET_NUMBER_OF_DESKTOPS",
            "_NET_DESKTOP_NAMES",
            "_NET_CURRENT_DESKTOP",
            "_NET_WM_DESKTOP",
            "_NET_WM_WINDOW_TYPE",
            "_NET_WM_WINDOW_TYPE_DOCK",
            "_NET_WM_WINDOW_TYPE_DESKTOP",
            "_NET_WM_STRUT",
            "_NET_WM_STRUT_PARTIAL",
            "_NET_WORKAREA",
        ] + WindowManager.ewmhSupported + WindowManager.extendedAtomNames + SystemTray.atomNames
    }
}
