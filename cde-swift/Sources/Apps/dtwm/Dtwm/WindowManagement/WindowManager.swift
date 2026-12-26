import CDEBus
import CX11
import DtPanelCore
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

private enum WMError: Error, CustomStringConvertible {
    case displayUnavailable(String?)
    case anotherWindowManager
    case visualUnavailable
    case rootSelectionFailed(UInt8)

    var description: String {
        switch self {
        case .displayUnavailable(let name):
            return "cannot open X display \(name ?? ProcessInfo.processInfo.environment["DISPLAY"] ?? "(unset)")"
        case .anotherWindowManager:
            return "another window manager already owns the X11 root window"
        case .visualUnavailable:
            return "cannot obtain the default X11 visual"
        case .rootSelectionFailed(let code):
            return "X11 rejected root-window event selection (error code \(code))"
        }
    }
}

private var startupXError: UInt8 = 0

final class WindowManager {
    var onQuitRequested: (() -> Void)?
    var onRestartRequested: (() -> Void)?
    let display: OpaquePointer
    let screen: Int32
    let root: Window
    let visual: UnsafeMutablePointer<Visual>
    let depth: Int32
    let blitter: XImageBlitter
    let colors: ColorResolver
    let renderer: DecorationRenderer
    /// Every atom of the WM, interned in one round trip (see atomNames).
    let atoms: AtomTable
    /// Typed ICCCM/EWMH property access.
    let props: XProperties
    /// Window → widget table for menus and dialogs (Expose repair).
    let router = XEventRouter()
    /// EWMH _NET_SUPPORTING_WM_CHECK child window.
    var supportingWindow: Window = 0
    /// _NET_SHOWING_DESKTOP state and the windows it hid.
    var showingDesktop = false
    var hiddenForDesktop: [Window] = []
    /// First event codes of the SHAPE and SYNC extensions (-1 = absent).
    var shapeEventBase: Int32 = -1
    var syncEventBase: Int32 = -1
    /// XSync alarm → client, for _NET_WM_SYNC_REQUEST completion.
    var syncAlarms: [UInt: Window] = [:]
    /// Window → colormap, maintained from ColormapNotify.
    var colormapCache: [Window: Colormap] = [:]
    /// Timers of the X thread (panel clock, throttled resize, pointer focus,
    /// batched session save). Idle WM = no wakeups.
    let scheduler = TimerScheduler()
    /// Results of background work are delivered to the X thread here.
    let mailbox = MainThreadMailbox()
    /// Serial queue for blocking file I/O (session persistence).
    let ioQueue = DispatchQueue(label: "dtwm.io", qos: .utility)
    /// Frames whose decoration must be repainted when the batch commits.
    var decorationQueue: [Window] = []
    /// Coalesces task-list/workspace refreshes of the built-in front panel.
    var frontPanelDirty = false
    /// Throttled opaque resize: newest target not yet applied.
    var pendingResize: (client: Window, frame: FrameRect, width: Int, height: Int)?
    var lastResizeApplied = Date.distantPast
    let configuration: MwmConfiguration
    let feedback: FeedbackWindow
    var iconBitmapCache: IconBitmapCache?
    var iconPlaces: [Window: Int] = [:]
    var windows: [Window: ManagedWindow] = [:]
    var windowOrder: [Window] = []
    var clientListOrder: [Window] = []
    var desktopWindows: Set<Window> = []
    /// The members of `desktopWindows` that are the desktop itself
    /// (_NET_WM_WINDOW_TYPE_DESKTOP, kept below every window).
    var backgroundWindows: Set<Window> = []
    /// The members of `desktopWindows` that are docks (kept above windows).
    var externalDocks: Set<Window> = []
    var wsmBackgroundWindow: Window = 0
    var clientForFrame: [Window: Window] = [:]
    var clientForIcon: [Window: Window] = [:]
    var activeClient: Window?
    var pendingCloseDeadlines: [Window: Date] = [:]
    var pointerColormapClient: Window?
    var drag: DragOperation?
    var pendingButtonAction: PendingButtonAction?
    var lastButtonClick: ButtonClickRecord?
    var lastButtonEvent: XButtonEvent?
    var replayedButtonEvent = false
    var cachedAttributesWindow: Window = 0
    var cachedWindowAttributes = XWindowAttributes()
    var pressedControl: (client: Window, control: FrameControl)?
    var popupMenu: PopupMenu?
    /// Launch (start) menu of the built-in front panel.
    var launchMenu: CascadeMenu?
    var launchMenuModel: LaunchMenuModel?
    var launchMenuWmActions: [MwmAction] = []
    var applicationGroups: [DesktopApplicationGroup] = []
    lazy var desktopIcons = DesktopIconCache(cdeIconDirectories: FpLoader().iconDirectories())
    var popupTarget: ManagedWindow?
    var workspacePresenceDialog: WorkspacePresenceDialog?
    var workspacePresenceTarget: Window?
    var instantTitleDialog: InstantTitleDialog?
    var instantTitleTarget: Window?
    var versionDialog: VersionDialog?
    var frontPanel: FrontPanel?
    /// The panel applets (clock, keyboard, network, ...) and the menu of one.
    var appletTray: AppletTray?
    var appletMenu: CascadeMenu?
    /// Icons of other programs in the panel.
    var systemTray: SystemTray?
    /// The notifications on the screen; made with the first one.
    var notifications: NotificationPresenter?
    var appletMenuActions: [() -> Void] = []
    /// XKB events (keyboard group changes) arrive with this code; -1 without XKB.
    var xkbEventBase: Int32 = -1
    /// The session bus: the Control Panel and the panel talk on it.
    var desktopBus: DesktopBus?
    var desktopBusTried = false
    let desktopActionController = FrontPanelController()
    var clientCommandMenus: [String: MwmMenu] = [:]
    var focusConfiguration = FocusConfiguration()
    var resources = MwmResources()
    var resourceDatabase = ""
    var modalGrabWindows: Set<Window> = []
    var colormapSubscriptions: [Window: (count: Int, addedMask: Bool)] = [:]
    var focusPriority: UInt64 = 0
    var pendingPointerFocus: (client: Window, deadline: Date)?
    var iconBoxes: [Int: IconBox] = [:]
    var workspaceForIconBox: [Window: Int] = [:]
    let sessionStore: SessionStore
    var sessionInterop: SessionInterop?
    let applicationName: String?
    let applicationIdentity: String
    var commandLineResourceDatabase = ResourceDatabase()
    var restoredSessionWindows: [WindowSessionState] = []
    var selectionOwners: Set<Atom> = []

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
    let wsmTransport: WsmSelectionTransport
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
    let clientCommandRegistry = ClientCommandRegistry()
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
    var workspaces = WorkspaceState()
    var cdeBridge: CdeWorkspaceBridge?
    var lastUserTime: Time = 0
    var shouldQuit = false
    var isShuttingDown = false
    var sessionSavePending = false
    var onWsmRequest: ((WSMProtocol.Request) -> WSMProtocol.Reply?)?

    init(
        displayName: String?,
        screenNumber: Int32? = nil,
        screenName: String? = nil,
        multiScreen: Bool = false,
        commandLineResources: String = "",
        applicationName: String? = nil,
        applicationIdentity: String? = nil,
        synchronous: Bool = false,
        language: String? = nil
    ) throws {
        self.applicationName = applicationName
        let inferredIdentity = URL(fileURLWithPath: CommandLine.arguments.first ?? "dtwm").lastPathComponent
        self.applicationIdentity = applicationIdentity ?? (inferredIdentity == "mwm" ? "mwm" : "dtwm")
        commandLineResourceDatabase = ResourceDatabase(commandLineResources, source: "-xrm")
        let environment = ProcessInfo.processInfo.environment
        var preliminaryResources = MwmResources()
        let preliminaryDatabaseText = Self.openedResourceDatabase(
            displayName: displayName,
            applicationIdentity: self.applicationIdentity,
            applicationName: applicationName,
            screenNumber: screenNumber,
            language: language
        )
        var preliminaryDatabase = ResourceDatabase(preliminaryDatabaseText)
        preliminaryDatabase.merge(commandLineResourceDatabase)
        preliminaryResources.merge(environment: environment)
        preliminaryResources.merge(
            preliminaryDatabase,
            screen: Int(screenNumber ?? 0),
            screenName: screenName,
            applicationName: applicationName,
            applicationIdentity: self.applicationIdentity
        )
        let userFile = (preliminaryResources.configFile
            ?? environment["MWMRC"]
            ?? environment["HOME"].map { "\($0)/.mwmrc" })
            .map { URL(fileURLWithPath: $0) }
        let systemFiles = Self.systemConfigurationFiles(
            environment: environment,
            applicationIdentity: self.applicationIdentity
        )
        configuration = try MwmConfiguration.load(
            userFile: userFile,
            systemFiles: systemFiles,
            implementation: self.applicationIdentity == "mwm" ? .mwm : .dtwm
        )
            .selecting(
                keyBindings: preliminaryResources.keyBindings,
                buttonBindings: preliminaryResources.buttonBindings,
                windowMenu: preliminaryResources.windowMenu
            )
        let opened: OpaquePointer?
        if let displayName {
            opened = displayName.withCString { XOpenDisplay($0) }
        } else {
            opened = XOpenDisplay(nil)
        }
        guard let display = opened else { throw WMError.displayUnavailable(displayName) }
        // Install a non-terminating X error handler before constructing X
        // resources. The old placement in prepare() left this initialization
        // window exposed to Xlib's process-exiting default handler.
        installWindowManagerXErrorHandler(applicationIdentity: self.applicationIdentity)
        if synchronous { _ = XSynchronize(display, 1) }
        self.display = display
        screen = screenNumber ?? XDefaultScreen(display)
        guard screen >= 0, screen < XScreenCount(display) else {
            XCloseDisplay(display)
            throw WMError.displayUnavailable(displayName)
        }
        let sessionURL: URL? = multiScreen
            ? UserHome.url
                .appendingPathComponent(".dtwm-swift", isDirectory: true)
                .appendingPathComponent("session-screen-\(screen).json")
            : nil
        sessionStore = SessionStore(fileURL: sessionURL)
        root = XRootWindow(display, screen)
        guard let visual = XDefaultVisual(display, screen) else {
            XCloseDisplay(display)
            throw WMError.visualUnavailable
        }
        self.visual = visual
        depth = XDefaultDepth(display, screen)
        atoms = AtomTable(display: display, names: Self.atomNames(screen: screen))
        props = XProperties(display: display, utf8String: atoms["UTF8_STRING"])
        blitter = XImageBlitter(display: display, root: root, visual: visual, depth: depth)
        colors = ColorResolver(display: display, colormap: XDefaultColormap(display, screen))
        renderer = DecorationRenderer(display: display, screen: screen, blitter: blitter, colors: colors)
        feedback = FeedbackWindow(display: display, root: root, visual: visual, blitter: blitter)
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
        wsmTransport = WsmSelectionTransport(display: display, screen: screen, root: root)
        resourceDatabase = preliminaryDatabaseText
        var effectiveResourceDatabase = ResourceDatabase(resourceDatabase)
        effectiveResourceDatabase.merge(commandLineResourceDatabase)
        resources = MwmResources()
        resources.merge(environment: ProcessInfo.processInfo.environment)
        resources.merge(
            effectiveResourceDatabase,
            screen: Int(screen),
            screenName: screenName ?? preliminaryResources.screenNames[Int(screen)],
            applicationName: applicationName,
            applicationIdentity: self.applicationIdentity
        )
        let configuredWorkspaceNames = resources.workspaceList
        workspaces = WorkspaceState(
            count: resources.effectiveWorkspaceCount,
            names: configuredWorkspaceNames.isEmpty ? nil : configuredWorkspaceNames
        )
        if let initialWorkspace = resources.initialWorkspace,
           let initialIndex = workspaces.index(named: initialWorkspace) {
            _ = workspaces.select(initialIndex)
        }
        if resources.dtLite {
            let binDirectory = ProcessInfo.processInfo.environment["DT_BIN"] ?? "/usr/dt/bin"
            if FileManager.default.fileExists(atPath: binDirectory) {
                let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
                let updatedPath = ([binDirectory] + path.split(separator: ":").map(String.init))
                    .joined(separator: ":")
                _ = updatedPath.withCString { setenv("PATH", $0, 1) }
            }
        }
        iconBitmapCache = IconBitmapCache(
            display: display,
            root: root,
            screen: screen,
            bitmapDirectory: resources.bitmapDirectory
        )
        for diagnostic in configuration.diagnostics {
            report(".mwmrc \(diagnostic)")
        }
        for diagnostic in resources.diagnostics {
            report(diagnostic)
        }
        loadFocusConfiguration()
    }

    /// Every atom the WM uses, interned in one round trip at startup.
    static func atomNames(screen: Int32) -> [String] {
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
        ] + ewmhSupported + extendedAtomNames + SystemTray.atomNames
    }

    static func systemConfigurationFiles(
        environment: [String: String], applicationIdentity: String
    ) -> [URL] {
        let prefix = environment["CDE_INSTALLATION_TOP"] ?? "/usr/dt"
        let roots = (environment["DT_CONFIG_PATH"] ?? "\(prefix)/config /etc/dt/config")
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        let locale = environment["LC_ALL"] ?? environment["LC_MESSAGES"] ?? environment["LANG"] ?? "C"
        var locales = ["C"]
        var normalized = locale
        if let modifier = normalized.firstIndex(of: "@") {
            normalized = String(normalized[..<modifier])
        }
        if let encoding = normalized.firstIndex(of: ".") {
            normalized = String(normalized[..<encoding])
        }
        let localeParts = normalized.split(separator: "_")
        if localeParts.count > 1 { locales.append(String(localeParts[0])) }
        if normalized != "C", normalized != "POSIX" { locales.append(normalized) }
        var seen = Set<String>()
        locales = locales.filter { seen.insert($0).inserted }

        let filenames = applicationIdentity == "mwm"
            ? ["sys.mwmrc", "sys.dtwmrc"]
            : ["sys.dtwmrc", "sys.mwmrc"]
        var paths = ["/etc/X11/mwm/system.mwmrc"]
        for root in roots {
            let candidates = [root] + locales.map { "\(root)/\($0)" }
            for directory in candidates {
                if let path = filenames
                    .map({ "\(directory)/\($0)" })
                    .first(where: { FileManager.default.fileExists(atPath: $0) }) {
                    paths.append(path)
                }
            }
        }
        return paths.map(URL.init(fileURLWithPath:))
    }

    deinit {
        cdeBridge = nil
        workspacePresenceDialog?.close()
        workspacePresenceDialog = nil
        instantTitleDialog?.close()
        instantTitleDialog = nil
        versionDialog?.close()
        versionDialog = nil
        notifications = nil
        systemTray = nil
        frontPanel?.close()
        frontPanel = nil
        iconBitmapCache = nil
        feedback.close()
        renderer.close()
        blitter.close()
        // WsmSelectionTransport shares this Display and its deinit destroys
        // the requestor window. Close it before releasing the X connection;
        // stored properties are destroyed only after this deinit body returns.
        wsmTransport.close()
        XCloseDisplay(display)
    }

    func prepare() throws {
        try claimRootWindow()
        installSignalHandlers()
        cdeBridge = try CdeWorkspaceBridge(display: display, root: root, workspaces: workspaces)
        claimSelections()
        publishSupportedAtoms()
        publishWorkspaceProperties()
        initializeExtensions()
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

    /// Releases CDE dtsession's WaitForWM() loop once initialization is complete.
    func notifySessionManagerReady() {
        let sessionInfo = readLongs(
            from: root, property: dtSmWindowInfo, type: dtSmWindowInfo, limit: 2
        )
        guard sessionInfo.count >= 2, sessionInfo[1] > 0 else { return }

        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.display = display
        event.xclient.window = Window(sessionInfo[1])
        event.xclient.message_type = dtSmWmProtocol
        event.xclient.format = 32
        event.xclient.data.l.0 = Int(dtWmReady)
        XSendEvent(display, event.xclient.window, 0, 0, &event)
        XFlush(display)
    }

    @discardableResult
    func sendSessionManagerRequest(_ request: Atom) -> Bool {
        let sessionInfo = readLongs(
            from: root, property: dtSmWindowInfo, type: dtSmWindowInfo, limit: 2
        )
        guard sessionInfo.count >= 2, sessionInfo[1] > 0 else { return false }

        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.display = display
        event.xclient.window = Window(sessionInfo[1])
        event.xclient.message_type = dtSmWmProtocol
        event.xclient.format = 32
        event.xclient.data.l.0 = Int(request)
        let sent = XSendEvent(display, event.xclient.window, 0, 0, &event)
        XFlush(display)
        return sent != 0
    }

    func run() throws {
        scheduleClock()
        var sources: [X11EventLoop.Source] = []
        if let descriptor = sessionInterop?.fileDescriptor {
            sources.append(X11EventLoop.Source(fileDescriptor: descriptor) { [weak self] in
                guard let self, let interop = self.sessionInterop else { return false }
                guard interop.processMessages() else {
                    interop.close()
                    self.sessionInterop = nil
                    return false
                }
                return true
            })
        }
        X11EventLoop(
            display: display, sources: sources, scheduler: scheduler, mailbox: mailbox,
            dispatch: { [unowned self] event in process(&event) }
        )
        .run(while: { !self.shouldQuit }, onBatchEnd: { self.commitBatch() })
        shutdown()
    }

    /// End of an event batch: everything invalidated while handling the
    /// batch is painted and published once, then the connection is flushed
    /// with a single write.
    /// The panel clock shows minutes: wake once at the start of each minute
    /// instead of every second.
    /// With seconds shown it wakes every second, still on the second.
    func scheduleClock() {
        var now = timespec()
        clock_gettime(CLOCK_REALTIME, &now)
        let fraction = Double(now.tv_nsec) / 1_000_000_000
        let seconds = appletTray?.clock.showsSeconds ?? false
        let delay = seconds ? 1 - fraction : 60 - Double(now.tv_sec % 60) - fraction
        scheduler.schedule("clock", after: delay + 0.05) { [unowned self] in
            frontPanel?.tick()
            scheduleClock()
        }
    }

    /// Timeouts and the throttled session save are checked once a second,
    /// but only while one of them is pending: an idle WM has no timer but
    /// the clock.
    private func scheduleHousekeepingIfNeeded() {
        guard sessionSavePending || !pendingCloseDeadlines.isEmpty || wsmTransport.hasPendingRequests else { return }
        scheduler.scheduleIfIdle("housekeeping", after: 1) { [unowned self] in
            wsmTransport.expireRequests()
            expireSaveYourselfCloses()
            if sessionSavePending { saveSessionInBackground() }
            scheduleHousekeepingIfNeeded()
        }
    }

    func commitBatch() {
        scheduleHousekeepingIfNeeded()
        if let pending = pendingPointerFocus {
            if !scheduler.isScheduled("pointer-focus") {
                scheduler.schedule("pointer-focus", after: pending.deadline.timeIntervalSinceNow) { [unowned self] in
                    firePendingPointerFocusIfDue()
                }
            }
        } else {
            scheduler.cancel("pointer-focus")
        }
        commitDecorations()
        if frontPanelDirty {
            frontPanelDirty = false
            frontPanel?.update(
                workspaces: (0..<workspaces.count).compactMap { workspaces.name(for: $0) },
                current: workspaces.current,
                windows: frontPanelTasks()
            )
        }
        XFlush(display)
    }

    func requestSignalShutdown() {
        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.display = display
        event.xclient.window = root
        event.xclient.message_type = signalShutdown
        event.xclient.format = 32
        event.xclient.data.l.0 = 1
        XSendEvent(display, root, 0, XEventMask.substructureNotify, &event)
        XFlush(display)
    }

    func sendWsmRequest(
        _ request: WSMProtocol.Request,
        to client: WSMProtocol.ClientType,
        completion: @escaping (Result<WSMProtocol.Reply, WsmSelectionTransport.Failure>) -> Void
    ) {
        do {
            try wsmTransport.request(request, to: client, time: lastUserTime, completion: completion)
        } catch {
            report("WSM request failed: \(error)")
        }
    }

    func shutdown() {
        guard !isShuttingDown else { return }
        isShuttingDown = true
        saveSession()
        sessionInterop?.close()
        sessionInterop = nil
        notifications?.closeAll()
        systemTray?.changed = {}
        systemTray?.close()
        for managed in windows.values.sorted(by: { $0.client < $1.client }) {
            if windows[managed.client] != nil { unmanage(managed, destroyed: false) }
        }
        for selection in selectionOwners {
            XSetSelectionOwner(display, selection, 0, 0)
        }
        wsmTransport.releaseAll()
        selectionOwners.removeAll()
        XDeleteProperty(display, root, netSupported)
        XDeleteProperty(display, root, netClientList)
        XDeleteProperty(display, root, netClientListStacking)
        XDeleteProperty(display, root, netActiveWindow)
        XDeleteProperty(display, root, netSupportingWmCheck)
        destroySupportingWindow()
        XSelectInput(display, root, 0)
        XSync(display, 0)
        renderer.close()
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
            selectionOwners.insert(wmSelection)
        } else {
            report("failed to own selection \(wmSelection)")
        }
        for selection in [wmQuerySelection] {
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
        props.writeAtoms(Self.ewmhSupported.map { atoms[$0] }, to: root, property: netSupported)
        XFlush(display)
    }

    static func openedResourceDatabase(
        displayName: String?,
        applicationIdentity: String,
        applicationName: String?,
        screenNumber: Int32?,
        language: String? = nil
    ) -> String {
        let display: OpaquePointer?
        if let displayName {
            display = displayName.withCString { XOpenDisplay($0) }
        } else {
            display = XOpenDisplay(nil)
        }
        guard let display else { return "" }
        defer { XCloseDisplay(display) }
        let serverDatabase = XResourceManagerString(display).map { String(cString: $0) } ?? ""
        let screenIndex = screenNumber ?? XDefaultScreen(display)
        let screenDatabase = XScreenResourceString(XScreenOfDisplay(display, screenIndex))
            .map { String(cString: $0) } ?? ""
        var environment = ProcessInfo.processInfo.environment
        if let language { environment["LC_ALL"] = language }
        return MwmResourceSourceLoader.load(
            applicationIdentity: applicationIdentity,
            applicationName: applicationName,
            serverDatabase: serverDatabase,
            screenDatabase: screenDatabase,
            environment: environment,
            hostName: displayName.flatMap { name in
                let host = name.split(separator: ":", maxSplits: 1).first.map(String.init) ?? ""
                return host.isEmpty || host == "unix" ? nil : host
            } ?? ProcessInfo.processInfo.hostName
        )
    }

    func report(_ message: String) {
        FileHandle.standardError.write(Data("\(applicationIdentity): \(message)\n".utf8))
    }

}
