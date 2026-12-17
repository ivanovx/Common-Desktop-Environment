import CX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

private enum XEventKind {
    static let keyPress: Int32 = 2
    static let buttonPress: Int32 = 4
    static let buttonRelease: Int32 = 5
    static let motionNotify: Int32 = 6
    static let enterNotify: Int32 = 7
    static let leaveNotify: Int32 = 8
    static let focusIn: Int32 = 9
    static let focusOut: Int32 = 10
    static let expose: Int32 = 12
    static let destroyNotify: Int32 = 17
    static let unmapNotify: Int32 = 18
    static let mapNotify: Int32 = 19
    static let configureNotify: Int32 = 22
    static let colormapNotify: Int32 = 32
    static let mapRequest: Int32 = 20
    static let reparentNotify: Int32 = 21
    static let configureRequest: Int32 = 23
    static let propertyNotify: Int32 = 28
    static let selectionClear: Int32 = 29
    static let selectionRequest: Int32 = 30
    static let selectionNotify: Int32 = 31
    static let clientMessage: Int32 = 33
}

private var xErrorHandlerApplicationName = "dtwm"
private let xErrorLogLock = NSLock()
private var xErrorCounts: [UInt8: Int] = [:]

private func shouldLogXError(_ code: UInt8) -> (log: Bool, count: Int) {
    xErrorLogLock.lock()
    defer { xErrorLogLock.unlock() }
    let previous = xErrorCounts[code, default: 0]
    let count = previous == Int.max ? Int.max : previous + 1
    xErrorCounts[code] = count
    return (count <= 8 || count.isMultiple(of: 100), count)
}

private func installWindowManagerXErrorHandler(applicationIdentity: String) {
    xErrorHandlerApplicationName = applicationIdentity
    _ = XSetErrorHandler { display, error in
        guard let display, let error else { return 0 }
        let code = error.pointee.error_code
        // X errors never terminate the WM. Log the first occurrences of every
        // code, including teardown races, then sample repeats to avoid stderr
        // floods if a bad client keeps issuing requests against stale XIDs.
        let occurrence = shouldLogXError(code)
        guard occurrence.log else { return 0 }
        var message = [CChar](repeating: 0, count: 256)
        XGetErrorText(display, Int32(code), &message, Int32(message.count))
        var requestName = [CChar](repeating: 0, count: 256)
        let requestKey = String(Int(error.pointee.request_code))
        _ = requestKey.withCString {
            XGetErrorDatabaseText(display, "XRequest", $0, " ", &requestName, Int32(requestName.count))
        }
        let description = String(cString: message)
        let request = String(cString: requestName).trimmingCharacters(in: .whitespaces)
        let serial = XNextRequest(display) - 1
        let report = """
        \(xErrorHandlerApplicationName): X error occurred during window management operation
          Description = '\(description)'
          MajorCode = \(error.pointee.request_code) (\(request))
          MinorCode = \(error.pointee.minor_code)
          ResourceID = \(error.pointee.resourceid)
          ErrorSerial = \(error.pointee.serial)
          CurrentSerial = \(serial)
          Occurrence = \(occurrence.count)

        """
        FileHandle.standardError.write(Data(report.utf8))
        return 0
    }
    _ = XSetIOErrorHandler { display in
        let displayName: String
        if let display, let value = XDisplayString(display) {
            displayName = String(cString: value)
        } else {
            displayName = "(unknown)"
        }
        FileHandle.standardError.write(Data("\(xErrorHandlerApplicationName): I/O error on display: \(displayName)\n".utf8))
        _exit(1)
    }
}

private func reraiseFatalSignal(_ signalNumber: Int32) {
    // Calling Xlib from a synchronous crash handler can deadlock if the crash
    // interrupted Xlib while its display lock was held. Let process exit
    // release the WM selection and input grabs instead.
    _ = signal(signalNumber, SIG_DFL)
    _ = raise(signalNumber)
    _exit(128 + signalNumber)
}

private enum XEventMask {
    static let buttonPress = 1 << 2
    static let buttonRelease = 1 << 3
    static let pointerMotion = 1 << 6
    static let colormapChange = 1 << 13
    static let enterWindow = 1 << 4
    static let leaveWindow = 1 << 5
    static let focusChange = 1 << 21
    static let exposure = 1 << 15
    static let structureNotify = 1 << 17
    static let substructureNotify = 1 << 19
    static let substructureRedirect = 1 << 20
    static let propertyChange = 1 << 22
}

private enum XConfigureMask {
    static let x = 1 << 0
    static let y = 1 << 1
    static let width = 1 << 2
    static let height = 1 << 3
    static let borderWidth = 1 << 4
    static let sibling = 1 << 5
    static let stackMode = 1 << 6
}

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

private struct DragOperation {
    enum Mode {
        case move
        case resize(ResizeEdges)
    }

    let client: Window
    var mode: Mode
    var startRootX: Int
    var startRootY: Int
    let origin: FrameRect
    var initial: FrameRect
    var latest: FrameRect
    var interactivePlacement = false
}

private struct PendingButtonAction {
    let button: Int
    let modifiers: UInt32
    let window: Window
    let context: MwmContext
    let client: Window?
    let requiresUngrab: Bool
    let rootX: Int
    let rootY: Int
}

private struct ButtonClickRecord {
    let button: Int
    let modifiers: UInt32
    let window: Window
    let context: MwmContext
    let client: Window?
    let time: Time
}

private final class ManagedWindow {
    let client: Window
    let frame: Window
    let gc: GC
    var originalBorderWidth: Int
    var title: String
    var clientWidth: Int
    var clientHeight: Int
    var policy: MotifWindowPolicy
    var sizeConstraints = ClientSizeConstraints()
    var pixmap: Pixmap = 0
    var pixmapWidth = 0
    var pixmapHeight = 0
    var active = false
    var lifecycle = WindowLifecycle(state: .withdrawn)
    var minimized: Bool {
        get { lifecycle.isIconic }
        set {
            if newValue {
                if lifecycle.state == .withdrawn { _ = lifecycle.manage(initialState: .iconic) }
                else { _ = lifecycle.minimize() }
            } else if lifecycle.state == .withdrawn {
                _ = lifecycle.manage(initialState: .normal)
            } else {
                _ = lifecycle.restore()
            }
        }
    }
    var workspace: Int?
    var hasExplicitWorkspace = false
    var occupiedWorkspaces: Set<Int>?
    var transientFor: Window?
    var restoreGeometry: FrameRect?
    var icon: IconWindow?
    var colormapWindows: [Window] = []
    var colormapIndex = 0
    var observedColormapWindows: Set<Window> = []
    var iconPixmap: Pixmap = 0
    var iconMask: Pixmap = 0
    var focusPriority: UInt64 = 0
    var fullscreenGeometry: FrameRect?
    var alwaysOnTop = false
    var alwaysBelow = false
    var demandsAttention = false
    var modal = false
    var clientResources = MwmResources()
    var windowGravity = 1
    var iconX: Int?
    var iconY: Int?
    var restoredFromSession = false
    var lastAppliedGeometry: AppliedWindowGeometry?

    init(
        client: Window,
        frame: Window,
        gc: GC,
        title: String,
        width: Int,
        height: Int,
        policy: MotifWindowPolicy,
        originalBorderWidth: Int
    ) {
        self.client = client
        self.frame = frame
        self.gc = gc
        self.originalBorderWidth = originalBorderWidth
        self.title = title
        self.policy = policy
        clientWidth = max(width, 1)
        clientHeight = max(height, 1)
    }

    var layout: FrameLayout {
        FrameLayout(clientWidth: clientWidth, clientHeight: clientHeight, metrics: policy.metrics)
    }

    var frameGeometry: FrameRect {
        FrameRect(x: 0, y: 0, width: layout.frameWidth, height: layout.frameHeight)
    }
}

private struct AppliedWindowGeometry: Equatable {
    let frame: FrameRect
    let clientX: Int
    let clientY: Int
    let clientWidth: Int
    let clientHeight: Int
}

private var startupXError: UInt8 = 0

final class WindowManager {
    var onQuitRequested: (() -> Void)?
    var onRestartRequested: (() -> Void)?
    private let display: OpaquePointer
    private let screen: Int32
    private let root: Window
    private let visual: UnsafeMutablePointer<Visual>
    private let depth: Int32
    private let renderer: FrameRenderer
    private let configuration: MwmConfiguration
    private let feedback: FeedbackWindow
    private var iconBitmapCache: IconBitmapCache?
    private var iconPlaces: [Window: Int] = [:]
    private var windows: [Window: ManagedWindow] = [:]
    private var windowOrder: [Window] = []
    private var clientListOrder: [Window] = []
    private var desktopWindows: Set<Window> = []
    private var wsmBackgroundWindow: Window = 0
    private var clientForFrame: [Window: Window] = [:]
    private var clientForIcon: [Window: Window] = [:]
    private var activeClient: Window?
    private var pendingCloseDeadlines: [Window: Date] = [:]
    private var pointerColormapClient: Window?
    private var drag: DragOperation?
    private var pendingButtonAction: PendingButtonAction?
    private var lastButtonClick: ButtonClickRecord?
    private var lastButtonEvent: XButtonEvent?
    private var replayedButtonEvent = false
    private var cachedAttributesWindow: Window = 0
    private var cachedWindowAttributes = XWindowAttributes()
    private var pressedControl: (client: Window, control: FrameControl)?
    private var popupMenu: PopupMenu?
    private var popupTarget: ManagedWindow?
    private var workspacePresenceDialog: WorkspacePresenceDialog?
    private var workspacePresenceTarget: Window?
    private var instantTitleDialog: InstantTitleDialog?
    private var instantTitleTarget: Window?
    private var versionDialog: VersionDialog?
    private var frontPanel: FrontPanel?
    private let desktopActionController = FrontPanelController()
    private var clientCommandMenus: [String: MwmMenu] = [:]
    private var focusConfiguration = FocusConfiguration()
    private var resources = MwmResources()
    private var resourceDatabase = ""
    private var modalGrabWindows: Set<Window> = []
    private var colormapSubscriptions: [Window: (count: Int, addedMask: Bool)] = [:]
    private var focusPriority: UInt64 = 0
    private var pendingPointerFocus: (client: Window, deadline: Date)?
    private var iconBoxes: [Int: IconBox] = [:]
    private var workspaceForIconBox: [Window: Int] = [:]
    private let sessionStore: SessionStore
    private var sessionInterop: SessionInterop?
    private let applicationName: String?
    private let applicationIdentity: String
    private var commandLineResourceDatabase = ResourceDatabase()
    private var restoredSessionWindows: [WindowSessionState] = []
    private var selectionOwners: Set<Atom> = []

    private let wmProtocols: Atom
    private let wmDeleteWindow: Atom
    private let wmTakeFocus: Atom
    private let wmChangeState: Atom
    private let wmSaveYourself: Atom
    private let signalShutdown: Atom
    private let wmState: Atom
    private let netSupported: Atom
    private let netClientList: Atom
    private let netClientListStacking: Atom
    private let netActiveWindow: Atom
    private let netWmName: Atom
    private let utf8String: Atom
    private let netWmState: Atom
    private let netWmStateMaximizedVert: Atom
    private let netWmStateMaximizedHorz: Atom
    private let netWmStateHidden: Atom
    private let netWmStateAbove: Atom
    private let netWmStateBelow: Atom
    private let netWmStateFullscreen: Atom
    private let netWmStateDemandsAttention: Atom
    private let netWmStateModal: Atom
    private let netWmStateSkipTaskbar: Atom
    private let netWmAllowedActions: Atom
    private let netWmActionMove: Atom
    private let netWmActionResize: Atom
    private let netWmActionMinimize: Atom
    private let netWmActionMaximizeHorz: Atom
    private let netWmActionMaximizeVert: Atom
    private let netWmActionClose: Atom
    private let netCloseWindow: Atom
    private let netRestackWindow: Atom
    private let netMoveresizeWindow: Atom
    private let netRequestFrameExtents: Atom
    private let netFrameExtents: Atom
    private let netWmPing: Atom
    private let netWmVisibleName: Atom
    private let netWmVisibleIconName: Atom
    private let netSupportingWmCheck: Atom
    private let targets: Atom
    private let multiple: Atom
    private let timestampAtom: Atom
    private let atomPair: Atom
    private let wsmTransport: WsmSelectionTransport
    private let wmNormalHints: Atom
    private let wmTransientFor: Atom
    private let wmHints: Atom
    private let wmColormapWindows: Atom
    private let motifWmHints: Atom
    private let motifWmMessages: Atom
    private let motifWmOffset: Atom
    private let wmClientId: Atom
    private let wmCommand: Atom
    private let smClientId: Atom
    private let dtSmWindowInfo: Atom
    private let dtSmWmProtocol: Atom
    private let dtWmReady: Atom
    private let dtWmExitSession: Atom
    private let dtWmLockDisplay: Atom
    private let motifWmDefineCommand: Atom
    private let motifWmIncludeCommand: Atom
    private let motifWmRemoveCommand: Atom
    private let motifWmEnableCommand: Atom
    private let motifWmDisableCommand: Atom
    private let motifWmRenameCommand: Atom
    private let motifWmInvokeCommand: Atom
    private let motifWmRequestCommand: Atom
    private let dtWorkspaceHints: Atom
    private let dtWorkspacePresence: Atom
    private let wmSelection: Atom
    private let wmQuerySelection: Atom
    private let clientCommandRegistry = ClientCommandRegistry()
    private let netNumberOfDesktops: Atom
    private let netDesktopNames: Atom
    private let netCurrentDesktop: Atom
    private let netWmDesktop: Atom
    private let netWmWindowType: Atom
    private let netWmWindowTypeDock: Atom
    private let netWmWindowTypeDesktop: Atom
    private let netWmStrut: Atom
    private let netWmStrutPartial: Atom
    private let netWorkarea: Atom
    private var workspaces = WorkspaceState()
    private var cdeBridge: CdeWorkspaceBridge?
    private var lastUserTime: Time = 0
    private var shouldQuit = false
    private var isShuttingDown = false
    private var sessionSavePending = false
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
            ? FileManager.default.homeDirectoryForCurrentUser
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
        renderer = FrameRenderer(display: display, visual: visual, screen: screen)
        feedback = FeedbackWindow(display: display, root: root, visual: visual)
        wmProtocols = XInternAtom(display, "WM_PROTOCOLS", 0)
        wmDeleteWindow = XInternAtom(display, "WM_DELETE_WINDOW", 0)
        wmTakeFocus = XInternAtom(display, "WM_TAKE_FOCUS", 0)
        wmChangeState = XInternAtom(display, "WM_CHANGE_STATE", 0)
        wmSaveYourself = XInternAtom(display, "WM_SAVE_YOURSELF", 0)
        signalShutdown = XInternAtom(display, "_DTWM_SWIFT_SIGNAL_SHUTDOWN", 0)
        wmState = XInternAtom(display, "WM_STATE", 0)
        netSupported = XInternAtom(display, "_NET_SUPPORTED", 0)
        netClientList = XInternAtom(display, "_NET_CLIENT_LIST", 0)
        netClientListStacking = XInternAtom(display, "_NET_CLIENT_LIST_STACKING", 0)
        netActiveWindow = XInternAtom(display, "_NET_ACTIVE_WINDOW", 0)
        netWmName = XInternAtom(display, "_NET_WM_NAME", 0)
        utf8String = XInternAtom(display, "UTF8_STRING", 0)
        netWmState = XInternAtom(display, "_NET_WM_STATE", 0)
        netWmStateMaximizedVert = XInternAtom(display, "_NET_WM_STATE_MAXIMIZED_VERT", 0)
        netWmStateMaximizedHorz = XInternAtom(display, "_NET_WM_STATE_MAXIMIZED_HORZ", 0)
        netWmStateHidden = XInternAtom(display, "_NET_WM_STATE_HIDDEN", 0)
        netWmStateAbove = XInternAtom(display, "_NET_WM_STATE_ABOVE", 0)
        netWmStateBelow = XInternAtom(display, "_NET_WM_STATE_BELOW", 0)
        netWmStateFullscreen = XInternAtom(display, "_NET_WM_STATE_FULLSCREEN", 0)
        netWmStateDemandsAttention = XInternAtom(display, "_NET_WM_STATE_DEMANDS_ATTENTION", 0)
        netWmStateModal = XInternAtom(display, "_NET_WM_STATE_MODAL", 0)
        netWmStateSkipTaskbar = XInternAtom(display, "_NET_WM_STATE_SKIP_TASKBAR", 0)
        netWmAllowedActions = XInternAtom(display, "_NET_WM_ALLOWED_ACTIONS", 0)
        netWmActionMove = XInternAtom(display, "_NET_WM_ACTION_MOVE", 0)
        netWmActionResize = XInternAtom(display, "_NET_WM_ACTION_RESIZE", 0)
        netWmActionMinimize = XInternAtom(display, "_NET_WM_ACTION_MINIMIZE", 0)
        netWmActionMaximizeHorz = XInternAtom(display, "_NET_WM_ACTION_MAXIMIZE_HORZ", 0)
        netWmActionMaximizeVert = XInternAtom(display, "_NET_WM_ACTION_MAXIMIZE_VERT", 0)
        netWmActionClose = XInternAtom(display, "_NET_WM_ACTION_CLOSE", 0)
        netCloseWindow = XInternAtom(display, "_NET_CLOSE_WINDOW", 0)
        netRestackWindow = XInternAtom(display, "_NET_RESTACK_WINDOW", 0)
        netMoveresizeWindow = XInternAtom(display, "_NET_MOVERESIZE_WINDOW", 0)
        netRequestFrameExtents = XInternAtom(display, "_NET_REQUEST_FRAME_EXTENTS", 0)
        netFrameExtents = XInternAtom(display, "_NET_FRAME_EXTENTS", 0)
        netWmPing = XInternAtom(display, "_NET_WM_PING", 0)
        netWmVisibleName = XInternAtom(display, "_NET_WM_VISIBLE_NAME", 0)
        netWmVisibleIconName = XInternAtom(display, "_NET_WM_VISIBLE_ICON_NAME", 0)
        netSupportingWmCheck = XInternAtom(display, "_NET_SUPPORTING_WM_CHECK", 0)
        targets = XInternAtom(display, "TARGETS", 0)
        multiple = XInternAtom(display, "MULTIPLE", 0)
        timestampAtom = XInternAtom(display, "TIMESTAMP", 0)
        atomPair = XInternAtom(display, "ATOM_PAIR", 0)
        wmNormalHints = XInternAtom(display, "WM_NORMAL_HINTS", 0)
        wmTransientFor = XInternAtom(display, "WM_TRANSIENT_FOR", 0)
        wmHints = XInternAtom(display, "WM_HINTS", 0)
        wmColormapWindows = XInternAtom(display, "WM_COLORMAP_WINDOWS", 0)
        motifWmHints = XInternAtom(display, "_MOTIF_WM_HINTS", 0)
        motifWmMessages = XInternAtom(display, "_MOTIF_WM_MESSAGES", 0)
        motifWmOffset = XInternAtom(display, "_MOTIF_WM_OFFSET", 0)
        wmClientId = XInternAtom(display, "WM_CLIENT_ID", 0)
        wmCommand = XInternAtom(display, "WM_COMMAND", 0)
        smClientId = XInternAtom(display, "SM_CLIENT_ID", 0)
        dtSmWindowInfo = XInternAtom(display, "_DT_SM_WINDOW_INFO", 0)
        dtSmWmProtocol = XInternAtom(display, "_DT_SM_WM_PROTOCOL", 0)
        dtWmReady = XInternAtom(display, "_DT_WM_READY", 0)
        dtWmExitSession = XInternAtom(display, "_DT_WM_EXIT_SESSION", 0)
        dtWmLockDisplay = XInternAtom(display, "_DT_WM_LOCK_DISPLAY", 0)
        motifWmDefineCommand = XInternAtom(display, "_MOTIF_WM_DEFINE_COMMAND", 0)
        motifWmIncludeCommand = XInternAtom(display, "_MOTIF_WM_INCLUDE_COMMAND", 0)
        motifWmRemoveCommand = XInternAtom(display, "_MOTIF_WM_REMOVE_COMMAND", 0)
        motifWmEnableCommand = XInternAtom(display, "_MOTIF_WM_ENABLE_COMMAND", 0)
        motifWmDisableCommand = XInternAtom(display, "_MOTIF_WM_DISABLE_COMMAND", 0)
        motifWmRenameCommand = XInternAtom(display, "_MOTIF_WM_RENAME_COMMAND", 0)
        motifWmInvokeCommand = XInternAtom(display, "_MOTIF_WM_INVOKE_COMMAND", 0)
        motifWmRequestCommand = XInternAtom(display, "_MOTIF_WM_REQUEST_COMMAND", 0)
        dtWorkspaceHints = XInternAtom(display, "_DT_WORKSPACE_HINTS", 0)
        dtWorkspacePresence = XInternAtom(display, "_DT_WORKSPACE_PRESENCE", 0)
        wmSelection = XInternAtom(display, "WM_S\(screen)", 0)
        wmQuerySelection = XInternAtom(display, "_MOTIF_WM_QUERY_\(screen)", 0)
        netNumberOfDesktops = XInternAtom(display, "_NET_NUMBER_OF_DESKTOPS", 0)
        netDesktopNames = XInternAtom(display, "_NET_DESKTOP_NAMES", 0)
        netCurrentDesktop = XInternAtom(display, "_NET_CURRENT_DESKTOP", 0)
        netWmDesktop = XInternAtom(display, "_NET_WM_DESKTOP", 0)
        netWmWindowType = XInternAtom(display, "_NET_WM_WINDOW_TYPE", 0)
        netWmWindowTypeDock = XInternAtom(display, "_NET_WM_WINDOW_TYPE_DOCK", 0)
        netWmWindowTypeDesktop = XInternAtom(display, "_NET_WM_WINDOW_TYPE_DESKTOP", 0)
        netWmStrut = XInternAtom(display, "_NET_WM_STRUT", 0)
        netWmStrutPartial = XInternAtom(display, "_NET_WM_STRUT_PARTIAL", 0)
        netWorkarea = XInternAtom(display, "_NET_WORKAREA", 0)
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

    private static func systemConfigurationFiles(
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
        frontPanel?.close()
        frontPanel = nil
        iconBitmapCache = nil
        feedback.close()
        renderer.close()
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
        setupFrontPanel()
        loadSession()
        adoptExistingWindows()
        updateWorkarea()
        frontPanel?.update(
            workspaces: (0..<workspaces.count).compactMap { workspaces.name(for: $0) },
            current: workspaces.current,
            windows: frontPanelTasks()
        )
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
    private func notifySessionManagerReady() {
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
    private func sendSessionManagerRequest(_ request: Atom) -> Bool {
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
        X11EventLoop(
            display: display,
            sessionFileDescriptor: sessionInterop?.fileDescriptor,
            dispatch: process,
            processSessionMessages: { [weak self] in
                guard let self, let interop = self.sessionInterop else { return false }
                guard interop.processMessages() else {
                    interop.close()
                    self.sessionInterop = nil
                    return false
                }
                return true
            }
        )
        .run(while: { !self.shouldQuit }, nextDeadline: {
            self.pendingPointerFocus?.deadline
        }, onDeadline: {
            self.firePendingPointerFocusIfDue()
        }, onTimer: {
            self.frontPanel?.tick()
            self.wsmTransport.expireRequests()
            self.expireSaveYourselfCloses()
            if self.sessionSavePending { self.saveSession() }
        })
        shutdown()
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

    private func shutdown() {
        guard !isShuttingDown else { return }
        isShuttingDown = true
        saveSession()
        sessionInterop?.close()
        sessionInterop = nil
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
        XSelectInput(display, root, 0)
        XSync(display, 0)
        renderer.close()
    }

    private func installSignalHandlers() {
        for signalNumber in [SIGILL, SIGFPE, SIGBUS, SIGSEGV] {
            _ = signal(signalNumber, reraiseFatalSignal)
        }
        #if canImport(Glibc)
        _ = signal(SIGSYS, reraiseFatalSignal)
        #endif
    }

    private func claimSelections() {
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
        writeCardinal(Int(root), to: root, property: netSupportingWmCheck)
        writeUtf8("\(applicationIdentity)-swift", to: root, property: netWmName)
    }

    private func claimRootWindow() throws {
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
        )
        XSync(display, 0)
        _ = XSetErrorHandler(oldHandler)
        if startupXError == 10 { throw WMError.anotherWindowManager }
        if startupXError != 0 { throw WMError.rootSelectionFailed(startupXError) }
    }

    private func publishSupportedAtoms() {
        let names = [
            "_NET_SUPPORTED",
            "_NET_CLIENT_LIST",
            "_NET_CLIENT_LIST_STACKING",
            "_NET_ACTIVE_WINDOW",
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
            "_NET_SUPPORTING_WM_CHECK",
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
        ]
        let atoms = names.map { XInternAtom(display, $0, 0) }
        atoms.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            _ = XChangeProperty(
                display,
                root,
                netSupported,
                Atom(4),
                32,
                0,
                UnsafeRawPointer(base).assumingMemoryBound(to: UInt8.self),
                Int32(buffer.count)
            )
        }
        XFlush(display)
    }

    private func adoptExistingWindows() {
        var rootReturn: Window = 0
        var parentReturn: Window = 0
        var children: UnsafeMutablePointer<Window>?
        var count: UInt32 = 0
        guard XQueryTree(display, root, &rootReturn, &parentReturn, &children, &count) != 0 else { return }
        defer { if let children { XFree(children) } }
        guard let children else { return }
        var clientIconWindows: Set<Window> = []
        for index in 0..<Int(count) {
            let candidate = children[index]
            guard let hints = XGetWMHints(display, candidate) else { continue }
            defer { XFree(hints) }
            if Int(hints.pointee.flags) & (1 << 3) != 0, hints.pointee.icon_window != 0 {
                clientIconWindows.insert(hints.pointee.icon_window)
            }
        }
        for index in 0..<Int(count) {
            let client = children[index]
            guard !clientIconWindows.contains(client) else { continue }
            guard let attributes = windowAttributes(for: client),
                  attributes.override_redirect == 0 else { continue }
            if isDesktopWindow(client) {
                registerDesktopWindow(client)
                continue
            }
            let existingWMState = readLongs(from: client, property: wmState, type: wmState, limit: 2).first
            let hasRestartIconicState = existingWMState == 3
            guard attributes.map_state != 0 || hasRestartIconicState else { continue }
            manage(client, attributes: attributes, activateAfterManagement: false)
        }
    }

    private func process(_ event: XEvent) {
        // WmMain.c invalidates WmGetWindowAttributes' cache once per event.
        cachedAttributesWindow = 0
        if event.type == XEventKind.buttonPress || event.type == XEventKind.buttonRelease {
            let button = event.xbutton
            replayedButtonEvent = lastButtonEvent.map { sameButtonEvent($0, button) } ?? false
            if !replayedButtonEvent { lastButtonEvent = button }
        }
        switch event.type {
        case XEventKind.keyPress:
            if !handleInstantTitleKeyPress(event.xkey) { handleKeyPress(event.xkey) }
        case XEventKind.mapRequest:
            handleMapRequest(event.xmaprequest)
        case XEventKind.configureRequest:
            handleConfigureRequest(event.xconfigurerequest)
        case XEventKind.expose:
            if event.xexpose.count != 0 { break }
            if frontPanel?.render(event.xexpose.window) == true {
                break
            } else if versionDialog?.window == event.xexpose.window {
                versionDialog?.render()
            } else if instantTitleDialog?.windowID == event.xexpose.window {
                instantTitleDialog?.render()
            } else if workspacePresenceDialog?.windowID == event.xexpose.window {
                workspacePresenceDialog?.render()
            } else if let box = iconBoxes.values.first(where: { $0.window == event.xexpose.window }) {
                box.render()
            } else if let client = clientForIcon[event.xexpose.window], let managed = windows[client] {
                managed.icon?.render(active: managed.active)
            } else if let popupMenu, event.xexpose.window == popupMenu.window {
                popupMenu.render()
            } else {
                handleExpose(event.xexpose)
            }
        case XEventKind.buttonPress:
            if !handleFrontPanelButtonPress(event.xbutton),
               !handleVersionButtonPress(event.xbutton),
               !handleInstantTitleButtonPress(event.xbutton),
               !handleWorkspacePresenceButtonPress(event.xbutton),
               !handlePopupButtonPress(event.xbutton) {
                if let box = iconBoxes.values.first(where: { $0.window == event.xbutton.window }) {
                    if !box.handleScroll(
                        button: event.xbutton.button, x: Int(event.xbutton.x), y: Int(event.xbutton.y)
                    ), let client = box.client(at: Int(event.xbutton.y), x: Int(event.xbutton.x)),
                       let managed = windows[client] {
                        if let binding = configuredButtonBinding(for: event.xbutton, context: .icon) {
                            execute(binding.action, for: managed, timestamp: event.xbutton.time)
                        } else if !beginConfiguredButtonAction(
                            event.xbutton, context: .icon, managed: managed
                        ) {
                            activate(managed, timestamp: event.xbutton.time)
                        }
                    }
                } else if let client = clientForIcon[event.xbutton.window], let managed = windows[client] {
                    if let binding = configuredButtonBinding(for: event.xbutton, context: .icon) {
                        execute(binding.action, for: managed, timestamp: event.xbutton.time)
                    } else if !beginConfiguredButtonAction(
                        event.xbutton, context: .icon, managed: managed
                    ) {
                        activate(managed, timestamp: event.xbutton.time)
                    }
                } else {
                    handleButtonPress(event.xbutton)
                }
            }
        case XEventKind.buttonRelease:
            handleButtonRelease(event.xbutton)
        case XEventKind.motionNotify:
            if let popupMenu, event.xmotion.window == popupMenu.window {
                popupMenu.render(highlighted: popupMenu.itemIndex(at: Int(event.xmotion.y)))
            } else {
                handleMotion(event.xmotion)
            }
        case XEventKind.enterNotify:
            handlePointerEnter(event.xcrossing)
        case XEventKind.leaveNotify:
            handlePointerLeave(event.xcrossing)
        case XEventKind.focusIn:
            handleFocusIn(event.xfocus)
        case XEventKind.focusOut:
            handleFocusOut(event.xfocus)
        case XEventKind.propertyNotify:
            handleProperty(event.xproperty)
        case XEventKind.destroyNotify:
            wsmTransport.requestorDestroyed(event.xdestroywindow.window)
            if let managed = windows[event.xdestroywindow.window] {
                unmanage(managed, destroyed: true)
            } else if desktopWindows.remove(event.xdestroywindow.window) != nil {
                if wsmBackgroundWindow == event.xdestroywindow.window { wsmBackgroundWindow = 0 }
                publishClientList()
                updateWorkarea()
            }
        case XEventKind.unmapNotify:
            handleUnmap(event.xunmap)
        case XEventKind.mapNotify:
            if event.xmap.event == root, isDesktopWindow(event.xmap.window) {
                registerDesktopWindow(event.xmap.window)
            }
        case XEventKind.reparentNotify:
            handleReparent(event.xreparent)
        case XEventKind.clientMessage:
            if frontPanel?.handleClientMessage(event.xclient) != true {
                handleClientMessage(event.xclient)
            }
        case XEventKind.selectionClear:
            selectionOwners.remove(event.xselectionclear.selection)
            wsmTransport.selectionLost(event.xselectionclear.selection)
        case XEventKind.selectionRequest:
            handleSelectionRequest(event.xselectionrequest)
        case XEventKind.selectionNotify:
            if wsmTransport.handle(event.xselection) {
                break
            } else if let command = frontPanel?.handleSelectionNotify(event.xselection) {
                launch(command)
            }
        case XEventKind.colormapNotify:
            handleColormapNotify(event.xcolormap)
        default:
            break
        }
    }

    private func handleMapRequest(_ request: XMapRequestEvent) {
        if let managed = windows[request.window] {
            if managed.minimized && !resources.deiconifyKeyFocus {
                _ = deiconify(managed)
            } else {
                activate(managed)
            }
            return
        }
        guard let attributes = windowAttributes(for: request.window) else { return }
        if isDesktopWindow(request.window) {
            registerDesktopWindow(request.window)
            XMapWindow(display, request.window)
            return
        }
        if attributes.override_redirect != 0 {
            XMapWindow(display, request.window)
        } else {
            manage(request.window, attributes: attributes, activateAfterManagement: true)
        }
    }

    private func manage(_ client: Window, attributes: XWindowAttributes, activateAfterManagement: Bool) {
        guard windows[client] == nil else { return }
        let clientWidth = max(Int(attributes.width), 1)
        let clientHeight = max(Int(attributes.height), 1)
        let transient = readTransientFor(client)
        let clientResources = readClientResources(client)
        let policy = readMotifPolicy(
            client,
            isTransient: transient.isTransient,
            resources: clientResources
        )
        let metrics = policy.metrics
        let layout = FrameLayout(clientWidth: clientWidth, clientHeight: clientHeight, metrics: metrics)
        let framePosition = initialFramePosition(
            client: client,
            attributes: attributes,
            layout: layout
        )
        let frame = XCreateSimpleWindow(
            display,
            root,
            framePosition.x,
            framePosition.y,
            UInt32(layout.frameWidth),
            UInt32(layout.frameHeight),
            0,
            0,
            0
        )
        guard frame != 0 else { return }

        XSelectInput(
            display,
            frame,
            XEventMask.exposure | XEventMask.buttonPress | XEventMask.buttonRelease
                | XEventMask.pointerMotion | XEventMask.substructureNotify | XEventMask.substructureRedirect
        )
        guard let gc = XCreateGC(display, frame, 0, nil) else {
            XDestroyWindow(display, frame)
            return
        }
        XSelectInput(
            display,
            client,
            XEventMask.structureNotify | XEventMask.propertyChange | XEventMask.colormapChange
            | XEventMask.enterWindow | XEventMask.leaveWindow | XEventMask.focusChange
        )
        installClientButtonGrabs(client)
        XAddToSaveSet(display, client)
        XSetWindowBorderWidth(display, client, 0)
        XReparentWindow(display, client, frame, Int32(layout.clientX), Int32(layout.clientY))
        let managed = ManagedWindow(
            client: client,
            frame: frame,
            gc: gc,
            title: readTitle(client),
            width: clientWidth,
            height: clientHeight,
            policy: policy,
            originalBorderWidth: Int(attributes.border_width)
        )
        managed.clientResources = clientResources
        let requestedWorkspace = readWorkspace(client)
        managed.workspace = requestedWorkspace.found ? requestedWorkspace.index : workspaces.current
        managed.hasExplicitWorkspace = requestedWorkspace.found
        managed.occupiedWorkspaces = managed.workspace.map { Set([$0]) }
        managed.transientFor = policy.inputMode == .systemModal
            ? nil
            : validTransientParent(transient.parent, for: client)
        if !requestedWorkspace.found, let parent = managed.transientFor, let leader = windows[parent] {
            managed.workspace = leader.workspace
        }
        loadSizeHints(for: managed)
        loadColormapWindows(for: managed)
        loadWMHints(for: managed, applyInitialState: true)
        if readLongs(from: client, property: wmState, type: wmState, limit: 2).first == 3 {
            managed.minimized = true
        }
        restoreSessionState(for: managed)
        loadWorkspaceHints(for: managed)
        if managed.lifecycle.state == .withdrawn {
            _ = managed.lifecycle.manage(initialState: .normal)
        }
        let constrained = managed.sizeConstraints.constrain(width: clientWidth, height: clientHeight)
        managed.clientWidth = constrained.width
        managed.clientHeight = constrained.height
        windows[client] = managed
        windowOrder.append(client)
        clientListOrder.append(client)
        clientForFrame[frame] = client
        resolveTransientRelationships()
        installModalGrab()
        applyGeometry(managed, frame: FrameRect(x: Int(framePosition.x), y: Int(framePosition.y),
                                                width: layout.frameWidth, height: layout.frameHeight))
        publishWindowWorkspace(managed)
        draw(managed)
        if managed.minimized {
            showIcon(for: managed)
            setWMState(client, state: 3)
            publishWindowState(managed)
        } else {
            XMapWindow(display, client)
            if isVisible(managed) { XMapWindow(display, frame) }
            setWMState(client, state: 1)
        }
        sendClientOffsetMessage(managed)
        publishWindowState(managed)
        publishAllowedActions(managed)
        publishFrameExtents(managed)
        publishClientList()
        if activateAfterManagement
            && !managed.minimized
            && resources.startupKeyFocus
            && resources.autoKeyFocus {
            activate(managed)
        }
        let arrangedInGrid = !managed.minimized && tileFourWindowsIfReady()
        if !arrangedInGrid, framePosition.interactive, !managed.restoredFromSession,
           !managed.minimized, isVisible(managed) {
            beginInteractivePlacement(managed)
        }
    }

    private func handleConfigureRequest(_ request: XConfigureRequestEvent) {
        guard let managed = windows[request.window] else {
            var changes = XWindowChanges()
            changes.x = request.x
            changes.y = request.y
            changes.width = request.width
            changes.height = request.height
            changes.border_width = request.border_width
            changes.sibling = request.above
            changes.stack_mode = request.detail
            XConfigureWindow(display, request.window, UInt32(request.value_mask), &changes)
            return
        }

        let mask = Int(request.value_mask)
        let geometryMask = XConfigureMask.x | XConfigureMask.y
            | XConfigureMask.width | XConfigureMask.height
        if mask & geometryMask != 0 {
            let old = currentFrameRect(managed)
            let savedGeometry = managed.fullscreenGeometry ?? managed.restoreGeometry
            let metrics = managed.policy.metrics
            let base = savedGeometry ?? old
            var x = base.x
            var y = base.y
            var width = max(1, base.width - metrics.border * 2)
            var height = max(1, base.height - metrics.titleHeight - metrics.border * 2)
            if mask & XConfigureMask.x != 0 {
                x = resources.positionIsFrame
                    ? Int(request.x)
                    : Int(request.x) - managed.layout.clientX
            }
            if mask & XConfigureMask.y != 0 {
                y = resources.positionIsFrame
                    ? Int(request.y)
                    : Int(request.y) - managed.layout.clientY
            }
            if mask & XConfigureMask.width != 0 { width = Int(request.width) }
            if mask & XConfigureMask.height != 0 { height = Int(request.height) }
            let constrained = managed.sizeConstraints.constrain(width: width, height: height)
            let requested = FrameRect(
                x: x,
                y: y,
                width: constrained.width + metrics.border * 2,
                height: constrained.height + metrics.titleHeight + metrics.border * 2
            )
            if managed.fullscreenGeometry != nil {
                managed.fullscreenGeometry = requested
            } else if managed.restoreGeometry != nil {
                managed.restoreGeometry = requested
            } else {
                managed.clientWidth = constrained.width
                managed.clientHeight = constrained.height
                let visibleRequest = resources.positionOnScreen ? forceOnScreen(requested) : requested
                if applyGeometry(managed, frame: visibleRequest) { draw(managed) }
            }
        }
        if mask & XConfigureMask.stackMode != 0 {
            // ConfigureRequest sibling IDs refer to client windows. The X
            // hierarchy contains manager-owned frames instead, so translate
            // the sibling before applying the requested stack mode.
            var changes = XWindowChanges()
            var configureMask = UInt32(1 << 6) // CWStackMode
            changes.stack_mode = request.detail
            if mask & XConfigureMask.sibling != 0 {
                let sibling = windows[request.above]?.frame
                    ?? clientForFrame[request.above].flatMap { windows[$0]?.frame }
                    ?? (desktopWindows.contains(request.above) ? request.above : nil)
                if let sibling, sibling != managed.frame {
                    changes.sibling = sibling
                    configureMask |= UInt32(XConfigureMask.sibling)
                } else if request.above != 0 && request.above != managed.client {
                    report("ignoring ConfigureRequest with invalid sibling \(request.above) for window \(managed.client)")
                }
            }
            XConfigureWindow(display, managed.frame, configureMask, &changes)
            if request.detail == 0 || request.detail == 1 {
                let leader = transientLeader(of: managed)
                let family = transientTree(of: leader)
                let familyIDs = Set(family.map(\.client))
                let siblingClient = windows[request.above]?.client ?? clientForFrame[request.above]
                if let siblingClient, let sibling = windows[siblingClient], !familyIDs.contains(sibling.client) {
                    restack(family, relativeTo: sibling, below: request.detail == 1)
                } else if request.above == 0 || (siblingClient.map({ familyIDs.contains($0) }) == true) {
                    if request.detail == 0 {
                        raiseTransientFamily(leader)
                    } else {
                        lowerTransientFamily(leader)
                    }
                }
            }
            publishClientStackingList()
        }
        // The client is reparented inside a manager-owned frame and its X
        // border is intentionally kept at zero. Keep the original border
        // captured at manage time so unmanage restores the actual client
        // decoration instead of a denied ConfigureRequest value.
    }

    private func handleExpose(_ event: XExposeEvent) {
        guard event.count == 0, let managed = clientForFrame[event.window].flatMap({ windows[$0] }) else { return }
        present(managed)
    }

    private func handleButtonPress(_ event: XButtonEvent) {
        lastUserTime = event.time
        if drag?.interactivePlacement == true { return }
        if replayedButtonEvent, resources.rootButtonClick, event.window == root,
           let binding = configuredButtonBinding(for: event, context: .root),
           case .postRootMenu = binding.action {
            return
        }
        if modalGrabWindows.contains(event.window) {
            let client = clientForFrame[event.window] ?? event.window
            if let requested = windows[client] {
                let modal = focusTarget(allowing: requested)
                activate(modal, timestamp: event.time)
            }
            XAllowEvents(display, 0, event.time)
            return
        }
        if event.window == root,
           let binding = configuredButtonBinding(for: event, context: .root) {
            execute(binding.action, for: nil, timestamp: event.time)
            return
        }
        if event.window == root, beginConfiguredButtonAction(event, context: .root, managed: nil) {
            return
        }
        if let managed = windows[event.window] {
            activate(managed, timestamp: event.time)
            if let binding = configuredButtonBinding(for: event, context: .client) {
                execute(binding.action, for: managed, timestamp: event.time)
                XAllowEvents(display, 0, event.time)
                return
            }
            if beginConfiguredButtonAction(event, context: .client, managed: managed) {
                XAllowEvents(display, 0, event.time)
                return
            }
            XAllowEvents(display, 2, event.time)
            return
        }
        if let client = clientForIcon[event.window], let managed = windows[client] {
            activate(managed, timestamp: event.time)
            if let binding = configuredButtonBinding(for: event, context: .icon) {
                execute(binding.action, for: managed, timestamp: event.time)
                return
            }
            if beginConfiguredButtonAction(event, context: .icon, managed: managed) { return }
            if event.button == 1 { restore(managed) }
            return
        }
        guard let client = clientForFrame[event.window], let managed = windows[client] else { return }
        activate(managed, timestamp: event.time)
        // The frame's close control is a window-scoped action. Give it
        // priority over generic `system`/`frame` button bindings so a custom
        // Btn1Down binding such as f.quit_mwm cannot turn the X button into a
        // session or window-manager exit.
        if event.button == 1,
           managed.policy.canClose,
           managed.layout.control(at: Int(event.x), y: Int(event.y)) == .close {
            if pendingButtonAction?.requiresUngrab == true {
                XUngrabPointer(display, event.time)
            }
            pendingButtonAction = nil
            lastButtonClick = nil
            guard XGrabPointer(
                display, event.window, 0, UInt32(XEventMask.buttonRelease),
                1, 1, 0, 0, event.time
            ) == 0 else { return }
            pressedControl = (client, .close)
            draw(managed, pressed: .close)
            return
        }
        let context = frameContext(for: event, managed: managed)
        if let binding = configuredButtonBinding(for: event, context: context) {
            execute(binding.action, for: managed, timestamp: event.time)
            if case .raise = binding.action, event.button == 1 {
                // Continue into the built-in title-bar click handling after raise.
            } else {
                return
            }
        }
        if beginConfiguredButtonAction(event, context: context, managed: managed) {
            return
        }
        guard event.button == 1 else { return }

        let x = Int(event.x)
        let y = Int(event.y)
        if let control = managed.layout.control(at: x, y: y), managed.policy.shows(control) {
            pressedControl = (client, control)
            draw(managed, pressed: control)
            return
        }

        let geometry = currentFrameRect(managed)
        let metrics = managed.policy.metrics
        let edges = managed.policy.hasResizeHandles && managed.policy.canResize
            ? resizeEdges(x: x, y: y, width: geometry.width, height: geometry.height, border: metrics.resizeBorder)
            : ResizeEdges(left: false, right: false, top: false, bottom: false)
        let mode: DragOperation.Mode
        if edges.left || edges.right || edges.top || edges.bottom {
            mode = .resize(edges)
        } else if managed.policy.canMove && managed.policy.hasTitle && y < metrics.border + metrics.titleHeight {
            mode = .move
        } else {
            return
        }

        if XGrabPointer(
            display,
            event.window,
            0,
            UInt32(XEventMask.pointerMotion | XEventMask.buttonRelease),
            1,
            1,
            0,
            0,
            0
        ) == 0 {
            drag = DragOperation(
                client: client,
                mode: mode,
                startRootX: Int(event.x_root),
                startRootY: Int(event.y_root),
                origin: geometry,
                initial: geometry,
                latest: geometry
            )
            showFeedback(for: managed, geometry: geometry, option: feedbackOption(for: mode))
        }
    }

    private func handleButtonRelease(_ event: XButtonEvent) {
        if let drag {
            if let managed = windows[drag.client] { commitDragGeometry(drag, managed: managed) }
            self.drag = nil
            feedback.hide()
            XUngrabPointer(display, 0)
            if drag.interactivePlacement { XUngrabKeyboard(display, 0) }
            repairPointerFocus()
            return
        }
        // Complete the close control before generic release/click bindings.
        // This keeps stale or user-defined `system` bindings from changing
        // the meaning of the X button on release.
        if let pressedControl, pressedControl.control == .close {
            self.pressedControl = nil
            XUngrabPointer(display, event.time)
            guard let managed = windows[pressedControl.client] else { return }
            draw(managed)
            guard managed.layout.control(at: Int(event.x), y: Int(event.y)) == .close else { return }
            requestClose(managed)
            return
        }
        if let pending = pendingButtonAction, pending.button == Int(event.button) {
            pendingButtonAction = nil
            if pending.requiresUngrab { XUngrabPointer(display, event.time) }
            guard pending.modifiers == normalizedButtonModifiers(event.state),
                  pending.window == event.window,
                  let context = buttonContext(for: event),
                  context.context == pending.context,
                  context.managed?.client == pending.client else { return }
            let managed = pending.client.flatMap { windows[$0] }
            if let binding = configuredButtonBinding(
                for: event, context: pending.context, kind: .release
            ) {
                execute(binding.action, for: managed, timestamp: event.time)
            }
            guard abs(Int(event.x_root) - pending.rootX) <= resources.moveThreshold,
                  abs(Int(event.y_root) - pending.rootY) <= resources.moveThreshold else {
                lastButtonClick = nil
                return
            }
            if let binding = configuredButtonBinding(
                for: event, context: pending.context, kind: .click
            ) {
                execute(binding.action, for: managed, timestamp: event.time)
            }
            if configuredButtonBinding(
                for: event, context: pending.context, kind: .doubleClick
            ) != nil {
                lastButtonClick = ButtonClickRecord(
                    button: pending.button,
                    modifiers: pending.modifiers,
                    window: pending.window,
                    context: pending.context,
                    client: pending.client,
                    time: event.time
                )
            }
        }
        guard let pressedControl else { return }
        self.pressedControl = nil
        guard let managed = windows[pressedControl.client] else { return }
        draw(managed)
        guard let released = managed.layout.control(at: Int(event.x), y: Int(event.y)),
              released == pressedControl.control else { return }
        switch released {
        case .close:
            requestClose(managed)
        case .maximize:
            toggleMaximize(managed)
        case .minimize:
            minimize(managed)
        }
    }

    private func handleMotion(_ event: XMotionEvent) {
        guard var drag, let managed = windows[drag.client] else { return }
        let dx = Int(event.x_root) - drag.startRootX
        let dy = Int(event.y_root) - drag.startRootY
        var resizing = false
        if case .resize = drag.mode { resizing = true }
        guard abs(dx) + abs(dy) >= resources.moveThreshold || resizing else {
            return
        }
        switch drag.mode {
        case .move:
            let position = FrameRect(
                x: drag.initial.x + dx,
                y: drag.initial.y + dy,
                width: drag.initial.width,
                height: drag.initial.height
            )
            if resources.moveOpaque {
                applyGeometry(managed, frame: position)
            }
            drag.latest = position
            self.drag = drag
            showFeedback(for: managed, geometry: position, option: .move)
        case .resize(let edges):
            let metrics = managed.policy.metrics
            let newFrame = FrameGeometry.resized(
                from: drag.initial,
                deltaX: dx,
                deltaY: dy,
                edges: edges,
                minimumWidth: managed.sizeConstraints.minimumWidth + metrics.border * 2,
                minimumHeight: managed.sizeConstraints.minimumHeight + metrics.titleHeight + metrics.border * 2
            )
            let constrained = managed.sizeConstraints.constrain(
                width: newFrame.width - metrics.border * 2,
                height: newFrame.height - metrics.titleHeight - metrics.border * 2
            )
            let width = constrained.width + metrics.border * 2
            let height = constrained.height + metrics.titleHeight + metrics.border * 2
            let x = edges.left ? drag.initial.maxX - width : newFrame.x
            let y = edges.top ? drag.initial.maxY - height : newFrame.y
            let target = FrameRect(x: x, y: y, width: width, height: height)
            if resources.moveOpaque {
                managed.clientWidth = constrained.width
                managed.clientHeight = constrained.height
                applyGeometry(managed, frame: target)
                draw(managed)
            }
            drag.latest = target
            self.drag = drag
            showFeedback(for: managed, geometry: target, option: .resize)
        }
    }

    private func handleProperty(_ event: XPropertyEvent) {
        if let bridge = cdeBridge, event.window == bridge.window {
            for command in bridge.requests(for: event) {
                switch command {
                case .goTo(let name):
                    if let index = bridge.workspaceIndex(named: name) {
                        selectWorkspace(index)
                    } else {
                        report("unknown CDE workspace: \(name)")
                    }
                case .action(let action):
                    execute(action, for: activeClient.flatMap { windows[$0] }, timestamp: lastUserTime)
                }
            }
            return
        }
        if desktopWindows.contains(event.window) {
            if event.atom == netWmStrut || event.atom == netWmStrutPartial {
                updateWorkarea()
            }
            return
        }
        if event.window == root, commandAtom(event.atom) != nil {
            processClientCommandProperty(event.atom)
            return
        }
        guard let managed = windows[event.window] else { return }
        if event.atom == Atom(39) || event.atom == netWmName {
            managed.title = readTitle(managed.client)
            draw(managed)
            managed.icon?.update(title: managed.title)
            frontPanel?.update(
                workspaces: (0..<workspaces.count).compactMap { workspaces.name(for: $0) },
                current: workspaces.current,
                windows: frontPanelTasks()
            )
            if managed.minimized {
                iconBoxes[managed.workspace ?? workspaces.current]?.add(
                    client: managed.client,
                    title: managed.title,
                    pixmap: managed.iconPixmap,
                    mask: managed.iconMask,
                    minimumSize: resources.iconImageMinimum ?? (16, 16),
                    maximumSize: resources.iconImageMaximum ?? (50, 50),
                    foreground: managed.clientResources.iconImageForeground,
                    background: managed.clientResources.iconImageBackground
                )
            }
        } else if event.atom == wmNormalHints {
            loadSizeHints(for: managed)
            let metrics = managed.policy.metrics
            if managed.fullscreenGeometry != nil || managed.restoreGeometry != nil {
                if managed.fullscreenGeometry != nil && managed.restoreGeometry == nil,
                   let saved = managed.fullscreenGeometry {
                    managed.fullscreenGeometry = constrainedRestoreGeometry(saved, metrics: metrics,
                                                                            constraints: managed.sizeConstraints,
                                                                            gravity: managed.windowGravity)
                } else if let saved = managed.restoreGeometry {
                    managed.restoreGeometry = constrainedRestoreGeometry(saved, metrics: metrics,
                                                                          constraints: managed.sizeConstraints,
                                                                          gravity: managed.windowGravity)
                }
                if managed.fullscreenGeometry == nil { resizeMaximized(managed) }
                draw(managed)
            } else {
                let old = currentFrameRect(managed)
                let constrained = managed.sizeConstraints.constrain(
                    width: managed.clientWidth,
                    height: managed.clientHeight
                )
                if constrained.width != managed.clientWidth || constrained.height != managed.clientHeight {
                    managed.clientWidth = constrained.width
                    managed.clientHeight = constrained.height
                    let width = managed.layout.frameWidth
                    let height = managed.layout.frameHeight
                    let adjusted = gravityAnchoredFrame(old, width: width, height: height,
                                                        gravity: managed.windowGravity)
                    applyGeometry(managed, frame: adjusted)
                    draw(managed)
                }
            }
            publishAllowedActions(managed)
        } else if event.atom == wmHints {
            loadWMHints(for: managed)
            repairActiveFocusIfNeeded(managed)
        } else if event.atom == wmProtocols {
            repairActiveFocusIfNeeded(managed)
        } else if event.atom == dtWorkspaceHints {
            loadWorkspaceHints(for: managed)
        } else if event.atom == motifWmHints {
            updateMotifPolicy(managed)
        } else if event.atom == wmTransientFor {
            updateMotifPolicy(managed)
            resolveTransientRelationships()
            if isVisible(managed) && !managed.minimized {
                raiseTransientFamily(managed)
            }
        } else if event.atom == wmColormapWindows {
            loadColormapWindows(for: managed)
        } else if event.atom == netWmDesktop {
            let requestedWorkspace = readWorkspace(managed.client)
            managed.workspace = requestedWorkspace.found ? requestedWorkspace.index : workspaces.current
            managed.occupiedWorkspaces = managed.workspace.map { Set([$0]) }
            publishWindowWorkspace(managed)
            updateVisibility(managed)
            reconcileActiveWindow()
        }
    }

    private func handleUnmap(_ event: XUnmapEvent) {
        if event.event == root, desktopWindows.remove(event.window) != nil {
            publishClientList()
            updateWorkarea()
            return
        }
        // The client selected StructureNotify on itself and its frame selected
        // SubstructureNotify. Xlib can therefore deliver the same withdrawal
        // through either event field. Handle both, while ignoring synthetic
        // unmaps generated by a parent ConfigureWindow operation. unmanage()
        // is idempotent through the lifecycle state, so the duplicate is safe.
        guard event.from_configure == 0,
              let managed = windows[event.window],
              event.window == managed.client,
              event.event == managed.client || event.event == managed.frame else { return }
        unmanage(managed, destroyed: false)
    }

    private func handleReparent(_ event: XReparentEvent) {
        guard let managed = windows[event.window], event.parent != managed.frame else { return }
        // Match C WmCEvent.c/WmManage.c: discard the stale frame and withdraw
        // the client when it has been reparented away from our client frame.
        unmanage(managed, destroyed: false)
    }

    private func handleClientMessage(_ event: XClientMessageEvent) {
        if event.window == root, event.message_type == signalShutdown {
            shouldQuit = true
            return
        }
        if commandAtom(event.message_type) != nil {
            processClientCommandMessage(event)
            return
        }
        if event.message_type == netCurrentDesktop, event.window == root {
            selectWorkspace(Int(event.data.l.0))
            return
        }
        guard let managed = windows[event.window] else { return }
        if event.message_type == wmSaveYourself || (event.message_type == wmProtocols
            && Atom(event.data.l.0) == wmSaveYourself) {
            // A client-side save notification must only persist our window
            // state. Broadcasting WM_SAVE_YOURSELF from saveSession() would
            // send the same message back to every client, including the
            // sender, creating an unbounded ClientMessage/event loop.
            saveSession()
            return
        }
        if event.message_type == wmChangeState {
            if event.data.l.0 == 3 { minimize(managed) } else if event.data.l.0 == 1 { activate(managed) }
            return
        }
        if event.message_type == motifWmMessages && Atom(event.data.l.0) == motifWmOffset {
            sendClientOffsetMessage(managed)
            return
        }
        if event.message_type == netActiveWindow {
            activate(managed, timestamp: Time(truncatingIfNeeded: event.data.l.1))
            return
        }
        if event.message_type == netWmDesktop {
            let requested = Int(event.data.l.0)
            managed.workspace = requested == Int(UInt32.max) || requested == -1
                ? nil
                : (workspaces.contains(requested) ? requested : managed.workspace)
            managed.occupiedWorkspaces = managed.workspace.map { Set([$0]) }
            publishWindowWorkspace(managed)
            updateVisibility(managed)
            reconcileActiveWindow()
            return
        }
        if event.message_type == netCloseWindow {
            requestClose(managed)
            return
        }
        if event.message_type == netRestackWindow {
            let detail = Int(event.data.l.2)
            if detail == 0 { raiseTransientFamily(managed) } else { XLowerWindow(display, managed.frame) }
            publishClientStackingList()
            return
        }
        if event.message_type == netRequestFrameExtents {
            publishFrameExtents(managed)
            return
        }
        if event.message_type == netMoveresizeWindow {
            handleNetMoveResize(event, managed: managed)
            return
        }
        if event.message_type == netWmPing {
            var reply = XEvent()
            reply.xclient = event
            reply.xclient.window = root
            XSendEvent(display, root, 0, 1 << 20, &reply)
            return
        }
        if event.message_type == wmProtocols && Atom(event.data.l.0) == netWmPing {
            return
        }
        if event.message_type == netWmState {
            let action = event.data.l.0
            updateEwmhState(managed, atom: Atom(event.data.l.1), action: action)
            updateEwmhState(managed, atom: Atom(event.data.l.2), action: action)
            publishWindowState(managed)
        }
    }

    private func updateEwmhState(_ managed: ManagedWindow, atom: Atom, action: Int) {
        guard atom != 0, (0...2).contains(action) else { return }
        func requested(_ enabled: Bool) -> Bool {
            action == 1 || (action == 2 && !enabled)
        }
        if atom == netWmStateMaximizedVert || atom == netWmStateMaximizedHorz {
            if requested(managed.restoreGeometry != nil) { maximize(managed) } else { restore(managed) }
        } else if atom == netWmStateHidden {
            if requested(managed.minimized) { minimize(managed) } else { activate(managed) }
        } else if atom == netWmStateAbove {
            managed.alwaysOnTop = requested(managed.alwaysOnTop)
            if managed.alwaysOnTop { managed.alwaysBelow = false; raiseTransientFamily(managed) }
        } else if atom == netWmStateBelow {
            managed.alwaysBelow = requested(managed.alwaysBelow)
            if managed.alwaysBelow { managed.alwaysOnTop = false; XLowerWindow(display, managed.frame) }
        } else if atom == netWmStateFullscreen {
            if requested(managed.fullscreenGeometry != nil) {
                guard managed.fullscreenGeometry == nil else { return }
                managed.fullscreenGeometry = currentFrameRect(managed)
                managed.clientWidth = Int(XDisplayWidth(display, screen))
                managed.clientHeight = Int(XDisplayHeight(display, screen))
                applyGeometry(managed, frame: FrameRect(x: 0, y: 0, width: managed.clientWidth, height: managed.clientHeight))
            } else if let geometry = managed.fullscreenGeometry {
                managed.fullscreenGeometry = nil
                let metrics = managed.policy.metrics
                managed.clientWidth = geometry.width - metrics.border * 2
                managed.clientHeight = geometry.height - metrics.titleHeight - metrics.border * 2
                applyGeometry(managed, frame: geometry)
            }
        } else if atom == netWmStateDemandsAttention {
            managed.demandsAttention = requested(managed.demandsAttention)
            draw(managed)
        } else if atom == netWmStateModal {
            managed.modal = requested(managed.modal)
            installModalGrab()
        }
        if atom == netWmStateAbove || atom == netWmStateBelow {
            publishClientStackingList()
        }
    }

    private func handleNetMoveResize(_ event: XClientMessageEvent, managed: ManagedWindow) {
        let direction = event.data.l.2
        var rect = currentFrameRect(managed)
        rect = FrameRect(
            x: event.data.l.0 == 0 ? rect.x : Int(event.data.l.0),
            y: event.data.l.1 == 0 ? rect.y : Int(event.data.l.1),
            width: event.data.l.3 == 0 ? rect.width : Int(event.data.l.3),
            height: event.data.l.4 == 0 ? rect.height : Int(event.data.l.4)
        )
        if direction == 8 || direction == 9 {
            beginInteractiveConfiguration(managed, resize: direction == 9)
            return
        }
        let metrics = managed.policy.metrics
        managed.clientWidth = max(1, rect.width - metrics.border * 2)
        managed.clientHeight = max(1, rect.height - metrics.titleHeight - metrics.border * 2)
        applyGeometry(managed, frame: rect)
        draw(managed)
    }

    private func resizeEdges(x: Int, y: Int, width: Int, height: Int, border: Int) -> ResizeEdges {
        let edge = border + 3
        return ResizeEdges(
            left: x < edge,
            right: x >= width - edge,
            top: y < edge,
            bottom: y >= height - edge
        )
    }

    private func windowAttributes(for window: Window) -> XWindowAttributes? {
        if cachedAttributesWindow == window {
            return cachedWindowAttributes
        }
        var attributes = XWindowAttributes()
        guard XGetWindowAttributes(display, window, &attributes) != 0 else {
            cachedAttributesWindow = 0
            return nil
        }
        cachedWindowAttributes = attributes
        cachedAttributesWindow = window
        return attributes
    }

    private func currentFrameRect(_ managed: ManagedWindow) -> FrameRect {
        guard let attributes = windowAttributes(for: managed.frame) else {
            return FrameRect(x: 0, y: 0, width: managed.layout.frameWidth, height: managed.layout.frameHeight)
        }
        var rootX: Int32 = 0
        var rootY: Int32 = 0
        var child: Window = 0
        _ = XTranslateCoordinates(display, managed.frame, root, 0, 0, &rootX, &rootY, &child)
        return FrameRect(
            x: Int(rootX),
            y: Int(rootY),
            width: Int(attributes.width),
            height: Int(attributes.height)
        )
    }

    @discardableResult
    private func applyGeometry(_ managed: ManagedWindow, frame: FrameRect) -> Bool {
        let layout = managed.layout
        let constrainedFrame = resources.positionOnScreen ? forceOnScreen(frame) : frame
        let application = AppliedWindowGeometry(
            frame: constrainedFrame,
            clientX: layout.clientX,
            clientY: layout.clientY,
            clientWidth: layout.clientWidth,
            clientHeight: layout.clientHeight
        )
        guard managed.lastAppliedGeometry != application else { return false }
        managed.lastAppliedGeometry = application
        XMoveResizeWindow(
            display,
            managed.frame,
            Int32(constrainedFrame.x),
            Int32(constrainedFrame.y),
            UInt32(layout.frameWidth),
            UInt32(layout.frameHeight)
        )
        XMoveResizeWindow(
            display,
            managed.client,
            Int32(layout.clientX),
            Int32(layout.clientY),
            UInt32(layout.clientWidth),
            UInt32(layout.clientHeight)
        )
        sendConfigureNotify(managed, frame: constrainedFrame)
        return true
    }

    private func sendConfigureNotify(_ managed: ManagedWindow, frame: FrameRect) {
        let layout = managed.layout
        var event = XEvent()
        event.xconfigure.type = XEventKind.configureNotify
        event.xconfigure.display = display
        event.xconfigure.event = managed.client
        event.xconfigure.window = managed.client
        event.xconfigure.x = Int32(frame.x + layout.clientX)
        event.xconfigure.y = Int32(frame.y + layout.clientY)
        event.xconfigure.width = Int32(layout.clientWidth)
        event.xconfigure.height = Int32(layout.clientHeight)
        event.xconfigure.border_width = 0
        event.xconfigure.above = 0
        event.xconfigure.override_redirect = 0
        XSendEvent(display, managed.client, 0, XEventMask.structureNotify, &event)
    }

    private func sendClientOffsetMessage(_ managed: ManagedWindow) {
        let layout = managed.layout
        guard resources.positionIsFrame,
              layout.clientX != 0 || layout.clientY != 0,
              readLongs(from: managed.client, property: motifWmMessages, type: 0, limit: 256)
                .contains(Int(motifWmOffset)) else { return }
        let offset = gravityOffset(
            managed.windowGravity, layout: layout, borderWidth: managed.originalBorderWidth
        )
        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.display = display
        event.xclient.window = managed.client
        event.xclient.message_type = motifWmMessages
        event.xclient.format = 32
        event.xclient.data.l.0 = Int(truncatingIfNeeded: motifWmOffset)
        event.xclient.data.l.1 = offset.x
        event.xclient.data.l.2 = managed.windowGravity == 5
            ? (layout.clientY - layout.clientX) / 2 : offset.y
        _ = withUnsafeMutablePointer(to: &event) {
            XSendEvent(display, managed.client, 0, 0, $0)
        }
    }

    private func draw(_ managed: ManagedWindow, pressed: FrameControl? = nil) {
        let layout = managed.layout
        if managed.pixmap == 0 || managed.pixmapWidth != layout.frameWidth || managed.pixmapHeight != layout.frameHeight {
            if managed.pixmap != 0 { XFreePixmap(display, managed.pixmap) }
            managed.pixmap = XCreatePixmap(display, managed.frame, UInt32(layout.frameWidth),
                                           UInt32(layout.frameHeight), UInt32(depth))
            managed.pixmapWidth = layout.frameWidth
            managed.pixmapHeight = layout.frameHeight
        }
        renderer.render(
            into: managed.pixmap,
            title: managed.title,
            width: layout.frameWidth,
            height: layout.frameHeight,
            active: managed.active,
            policy: managed.policy,
            resources: managed.clientResources,
            bitmapCache: iconBitmapCache,
            pressedControl: pressed
        )
        present(managed)
    }

    private func present(_ managed: ManagedWindow) {
        guard managed.pixmap != 0 else { return }
        let layout = managed.layout
        XCopyArea(display, managed.pixmap, managed.frame, managed.gc, 0, 0,
                  UInt32(layout.frameWidth), UInt32(layout.frameHeight), 0, 0)
        XFlush(display)
    }

    private func activate(_ managed: ManagedWindow, timestamp: Time = 0, raise: Bool = true) {
        let activationTarget = focusTarget(allowing: managed)
        guard activationTarget === managed else {
            activateModal(activationTarget, timestamp: timestamp)
            return
        }
        guard canReceiveFocus(managed) else { return }
        let leader = transientLeader(of: managed)
        if let workspace = leader.workspace, workspace != workspaces.current {
            selectWorkspace(workspace, activateVisible: false)
        }
        _ = deiconify(leader)
        if let activeClient, let previous = windows[activeClient], previous !== managed {
            previous.active = false
            draw(previous)
        }
        activeClient = managed.client
        managed.active = true
        focusPriority &+= 1
        managed.focusPriority = focusPriority
        managed.icon?.hide()
        if raise { raiseTransientFamily(managed) }
        let focusTime = timestamp == 0 ? lastUserTime : timestamp
        if clientAcceptsInput(managed.client) {
            XSetInputFocus(display, managed.client, 1, focusTime)
        }
        if supportsProtocol(wmTakeFocus, client: managed.client) {
            sendProtocol(wmTakeFocus, to: managed.client, timestamp: focusTime)
        }
        installModalGrab()
        if focusConfiguration.colormap == .keyboard {
            installActiveColormap()
        }
        draw(managed)
        var active = managed.client
        withUnsafePointer(to: &active) { pointer in
            _ = XChangeProperty(
                display,
                root,
                netActiveWindow,
                Atom(33),
                32,
                0,
                UnsafeRawPointer(pointer).assumingMemoryBound(to: UInt8.self),
                1
            )
        }
        frontPanel?.update(
            workspaces: (0..<workspaces.count).compactMap { workspaces.name(for: $0) },
            current: workspaces.current,
            windows: frontPanelTasks()
        )
    }

    private func activateModal(_ managed: ManagedWindow, timestamp: Time) {
        guard canReceiveFocus(managed) else { return }
        if managed.minimized {
            for member in transientTree(of: transientLeader(of: managed)) {
                member.minimized = false
                removeFromIconBox(member)
                if isVisible(member) {
                    XMapWindow(display, member.client)
                    XMapWindow(display, member.frame)
                }
                setWMState(member.client, state: 1)
                publishWindowState(member)
            }
        }
        if let activeClient, let previous = windows[activeClient], previous !== managed {
            previous.active = false
            draw(previous)
        }
        activeClient = managed.client
        managed.active = true
        raiseTransientFamily(managed)
        let focusTime = timestamp == 0 ? lastUserTime : timestamp
        if clientAcceptsInput(managed.client) {
            XSetInputFocus(display, managed.client, 1, focusTime)
        }
        if supportsProtocol(wmTakeFocus, client: managed.client) {
            sendProtocol(wmTakeFocus, to: managed.client, timestamp: focusTime)
        }
        installModalGrab()
        draw(managed)
        var active = managed.client
        withUnsafePointer(to: &active) { pointer in
            _ = XChangeProperty(
                display,
                root,
                netActiveWindow,
                Atom(33),
                32,
                0,
                UnsafeRawPointer(pointer).assumingMemoryBound(to: UInt8.self),
                1
            )
        }
    }

    private func minimize(_ managed: ManagedWindow) {
        let leader = transientLeader(of: managed)
        guard leader.policy.canMinimize else { return }
        let tree = transientTree(of: leader)
        let containsActiveWindow = activeClient.map { active in
            tree.contains(where: { $0.client == active })
        } ?? false
        for member in tree.reversed() {
            member.minimized = true
            setWMState(member.client, state: 3)
            publishWindowState(member)
            XUnmapWindow(display, member.frame)
            if member.active { member.active = false }
            member.icon?.hide()
            iconBoxes[member.workspace ?? workspaces.current]?.add(
                client: member.client,
                title: member.title,
                pixmap: member.iconPixmap,
                mask: member.iconMask,
                minimumSize: resources.iconImageMinimum ?? (16, 16),
                maximumSize: resources.iconImageMaximum ?? (50, 50),
                foreground: member.clientResources.iconImageForeground,
                background: member.clientResources.iconImageBackground
            )
        }
        if let pointerColormapClient, tree.contains(where: { $0.client == pointerColormapClient }) {
            self.pointerColormapClient = nil
            if focusConfiguration.colormap == .pointer { installActiveColormap() }
        }
        installModalGrab()
        frontPanel?.update(
            workspaces: (0..<workspaces.count).compactMap { workspaces.name(for: $0) },
            current: workspaces.current,
            windows: frontPanelTasks()
        )
        if resources.lowerOnIconify { XLowerWindow(display, leader.frame) }
        showIcon(for: leader)
        guard containsActiveWindow else { return }

        activeClient = nil
        XDeleteProperty(display, root, netActiveWindow)
        XSetInputFocus(display, root, 1, 0)
        let treeWindows = Set(tree.map(\.client))
        if let next = bestPreviousFocus(excluding: treeWindows) {
            activate(next)
        } else {
            installActiveColormap()
            for member in tree { draw(member) }
        }
    }

    private func toggleMaximize(_ managed: ManagedWindow) {
        if managed.restoreGeometry == nil { maximize(managed) } else { restore(managed) }
    }

    private func maximize(_ managed: ManagedWindow) {
        guard managed.policy.canMaximize else { return }
        if managed.restoreGeometry == nil { managed.restoreGeometry = currentFrameRect(managed) }
        resizeMaximized(managed)
        publishWindowState(managed)
        draw(managed)
    }

    private func resizeMaximized(_ managed: ManagedWindow) {
        let area = workarea()
        let metrics = managed.policy.metrics
        let constrained = managed.sizeConstraints.constrain(
            width: area.width - metrics.border * 2,
            height: area.height - metrics.titleHeight - metrics.border * 2
        )
        managed.clientWidth = constrained.width
        managed.clientHeight = constrained.height
        applyGeometry(managed, frame: area)
    }

    @discardableResult
    private func deiconify(_ managed: ManagedWindow) -> Bool {
        let leader = transientLeader(of: managed)
        guard leader.minimized else { return false }
        for member in transientTree(of: leader) {
            member.minimized = false
            removeFromIconBox(member)
            if isVisible(member) {
                XMapWindow(display, member.client)
                XMapWindow(display, member.frame)
            }
            setWMState(member.client, state: 1)
            publishWindowState(member)
        }
        _ = tileFourWindowsIfReady()
        frontPanel?.update(
            workspaces: (0..<workspaces.count).compactMap { workspaces.name(for: $0) },
            current: workspaces.current,
            windows: frontPanelTasks()
        )
        return true
    }

    private func restore(_ managed: ManagedWindow) {
        if deiconify(managed) {
            if resources.deiconifyKeyFocus { activate(managed) }
            return
        }
        restoreGeometry(managed)
    }

    private func restoreGeometry(_ managed: ManagedWindow) {
        guard let geometry = managed.restoreGeometry else { return }
        managed.restoreGeometry = nil
        let metrics = managed.policy.metrics
        managed.clientWidth = max(1, geometry.width - metrics.border * 2)
        managed.clientHeight = max(1, geometry.height - metrics.titleHeight - metrics.border * 2)
        applyGeometry(managed, frame: geometry)
        publishWindowState(managed)
        draw(managed)
    }

    private func publishWindowState(_ managed: ManagedWindow) {
        var atoms: [Atom] = []
        if managed.restoreGeometry != nil {
            atoms.append(contentsOf: [netWmStateMaximizedVert, netWmStateMaximizedHorz])
        }
        if managed.minimized { atoms.append(netWmStateHidden) }
        if managed.alwaysOnTop { atoms.append(netWmStateAbove) }
        if managed.alwaysBelow { atoms.append(netWmStateBelow) }
        if managed.fullscreenGeometry != nil { atoms.append(netWmStateFullscreen) }
        if managed.demandsAttention { atoms.append(netWmStateDemandsAttention) }
        if managed.modal { atoms.append(netWmStateModal) }
        atoms.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display,
                managed.client,
                netWmState,
                Atom(4),
                32,
                0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            )
        }
        publishClientStackingList()
        frontPanel?.update(
            workspaces: (0..<workspaces.count).compactMap { workspaces.name(for: $0) },
            current: workspaces.current,
            windows: frontPanelTasks()
        )
    }

    private func publishAllowedActions(_ managed: ManagedWindow) {
        var actions: [Atom] = []
        if managed.policy.canMove { actions.append(netWmActionMove) }
        if managed.policy.canResize { actions.append(netWmActionResize) }
        if managed.policy.canMinimize { actions.append(netWmActionMinimize) }
        if managed.policy.canMaximize {
            actions.append(contentsOf: [netWmActionMaximizeHorz, netWmActionMaximizeVert])
        }
        if managed.policy.canClose { actions.append(netWmActionClose) }
        actions.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display,
                managed.client,
                netWmAllowedActions,
                Atom(4),
                32,
                0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            )
        }
    }

    private func publishFrameExtents(_ managed: ManagedWindow) {
        let metrics = managed.policy.metrics
        let values = [metrics.border, metrics.border, metrics.border + metrics.titleHeight, metrics.border]
        values.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display,
                managed.client,
                netFrameExtents,
                Atom(6),
                32,
                0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            )
        }
    }

    private func requestClose(_ managed: ManagedWindow) {
        guard managed.policy.canClose else { return }
        if supportsProtocol(wmDeleteWindow, client: managed.client) {
            // Let the client perform its normal close handling. If it ignores
            // the request, leave it alone rather than bypassing an unsaved
            // changes prompt or terminating its X connection.
            sendProtocol(wmDeleteWindow, to: managed.client, timestamp: lastUserTime)
            return
        }

        if supportsProtocol(wmSaveYourself, client: managed.client) {
            // Give legacy clients a bounded chance to save before withdrawing
            // the selected window, without terminating their whole X client.
            let timeout = max(1, resources.quitTimeout)
            pendingCloseDeadlines[managed.client] = Date().addingTimeInterval(Double(timeout) / 1_000)
            sendProtocol(wmSaveYourself, to: managed.client, timestamp: lastUserTime)
            return
        }

        // X11 has no portable per-window kill operation. For clients without
        // either close protocol, withdraw the selected window rather than
        // XKillClient, which can close every window on that connection.
        withdrawForClose(managed)
    }

    private func expireSaveYourselfCloses() {
        let now = Date()
        let expired = pendingCloseDeadlines.compactMap { client, deadline in
            deadline <= now ? client : nil
        }
        for client in expired {
            pendingCloseDeadlines.removeValue(forKey: client)
            if let managed = windows[client] { withdrawForClose(managed) }
        }
    }

    private func withdrawForClose(_ managed: ManagedWindow) {
        guard windows[managed.client] != nil else { return }
        XUnmapWindow(display, managed.client)
        XFlush(display)
    }

    private func supportsProtocol(_ protocolAtom: Atom, client: Window) -> Bool {
        var protocols: UnsafeMutablePointer<Atom>?
        var count: Int32 = 0
        guard XGetWMProtocols(display, client, &protocols, &count) != 0 else { return false }
        defer { if let protocols { XFree(protocols) } }
        guard let protocols else { return false }
        return (0..<Int(count)).contains { protocols[$0] == protocolAtom }
    }

    private func clientAcceptsInput(_ client: Window) -> Bool {
        guard let hints = XGetWMHints(display, client) else { return true }
        defer { XFree(hints) }
        return Int(hints.pointee.flags) & 1 == 0 || hints.pointee.input != 0
    }

    private func canReceiveFocus(_ managed: ManagedWindow) -> Bool {
        clientAcceptsInput(managed.client) || supportsProtocol(wmTakeFocus, client: managed.client)
    }

    private func repairActiveFocusIfNeeded(_ managed: ManagedWindow) {
        guard activeClient == managed.client, !canReceiveFocus(managed) else { return }
        managed.active = false
        activeClient = nil
        XDeleteProperty(display, root, netActiveWindow)
        XSetInputFocus(display, root, 1, lastUserTime)
        draw(managed)
        if let next = bestPreviousFocus(excluding: [managed.client]) {
            activate(next)
        } else {
            installActiveColormap()
        }
    }

    private func sendProtocol(_ protocolAtom: Atom, to client: Window, timestamp: Time) {
        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.window = client
        event.xclient.message_type = wmProtocols
        event.xclient.format = 32
        event.xclient.data.l = (Int(protocolAtom), Int(truncatingIfNeeded: timestamp), 0, 0, 0)
        XSendEvent(display, client, 0, 0, &event)
        XFlush(display)
    }

    private func setWMState(_ client: Window, state: Int) {
        var values = [state, 0]
        values.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            _ = XChangeProperty(
                display,
                client,
                wmState,
                wmState,
                32,
                0,
                UnsafeMutableRawPointer(base).assumingMemoryBound(to: UInt8.self),
                Int32(buffer.count)
            )
        }
    }

    private func publishClientList() {
        let clients = clientListOrder.filter { windows[$0] != nil } + desktopWindows.sorted()
        writeWindowList(clients, property: netClientList)
        publishClientStackingList()
        frontPanel?.update(
            workspaces: (0..<workspaces.count).compactMap { workspaces.name(for: $0) },
            current: workspaces.current,
            windows: frontPanelTasks()
        )
    }

    private func publishClientStackingList() {
        var rootReturn: Window = 0
        var parentReturn: Window = 0
        var children: UnsafeMutablePointer<Window>?
        var count: UInt32 = 0
        var stacking: [Window] = []
        var stackedClients: [Window] = []
        if XQueryTree(display, root, &rootReturn, &parentReturn, &children, &count) != 0 {
            if let children {
                defer { XFree(children) }
                for index in 0..<Int(count) {
                    let child = children[index]
                    if let client = clientForFrame[child], windows[client] != nil {
                        stacking.append(client)
                        stackedClients.append(client)
                    } else if desktopWindows.contains(child) {
                        stacking.append(child)
                    }
                }
            }
        }
        let stackedSet = Set(stackedClients)
        windowOrder = stackedClients + windowOrder.filter { !stackedSet.contains($0) && windows[$0] != nil }
        writeWindowList(stacking, property: netClientListStacking)
    }

    private func writeWindowList(_ clients: [Window], property: Atom) {
        clients.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display,
                root,
                property,
                Atom(33),
                32,
                0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            )
        }
    }

    private func isDesktopWindow(_ window: Window) -> Bool {
        let types = readLongs(from: window, property: netWmWindowType, type: Atom(4), limit: 32)
        return types.contains(Int(netWmWindowTypeDock)) || types.contains(Int(netWmWindowTypeDesktop))
    }

    private func registerDesktopWindow(_ window: Window) {
        guard desktopWindows.insert(window).inserted else { return }
        XSelectInput(display, window, XEventMask.structureNotify | XEventMask.propertyChange)
        publishClientList()
        updateWorkarea()
    }

    private func workarea() -> FrameRect {
        let screenWidth = Int(XDisplayWidth(display, screen))
        let screenHeight = Int(XDisplayHeight(display, screen))
        var left = 0
        var right = 0
        var top = 0
        var bottom = 0

        for window in desktopWindows {
            var strut = readLongs(from: window, property: netWmStrutPartial, type: Atom(6), limit: 12)
            let partial = strut.count == 12
            if !partial {
                strut = readLongs(from: window, property: netWmStrut, type: Atom(6), limit: 4)
            }
            guard strut.count >= 4 else { continue }
            if !partial || (strut[4] <= screenHeight - 1 && strut[5] >= 0 && strut[4] <= strut[5]) {
                left = max(left, min(strut[0], screenWidth))
            }
            if !partial || (strut[6] <= screenHeight - 1 && strut[7] >= 0 && strut[6] <= strut[7]) {
                right = max(right, min(strut[1], screenWidth))
            }
            if !partial || (strut[8] <= screenWidth - 1 && strut[9] >= 0 && strut[8] <= strut[9]) {
                top = max(top, min(strut[2], screenHeight))
            }
            if !partial || (strut[10] <= screenWidth - 1 && strut[11] >= 0 && strut[10] <= strut[11]) {
                bottom = max(bottom, min(strut[3], screenHeight))
            }
        }

        left = min(left, max(screenWidth - 1, 0))
        top = min(top, max(screenHeight - 1, 0))
        right = min(right, max(screenWidth - left - 1, 0))
        bottom = min(bottom, max(screenHeight - top - 1, 0))
        return FrameRect(
            x: left,
            y: top,
            width: screenWidth - left - right,
            height: screenHeight - top - bottom
        )
    }

    /// Once the current workspace has four ordinary windows, arrange them in
    /// a 2x2 grid inside the workarea (which already excludes the bottom dock).
    /// Respect each client's move/resize policy and ICCCM size constraints; if
    /// any client cannot fit, leave the current layout untouched.
    @discardableResult
    private func tileFourWindowsIfReady() -> Bool {
        let candidates = clientListOrder.compactMap { windows[$0] }.filter {
            $0.transientFor == nil
                && isVisible($0)
                && !$0.minimized
                && $0.restoreGeometry == nil
                && $0.fullscreenGeometry == nil
        }
        guard candidates.count == 4,
              candidates.allSatisfy({ $0.policy.canMove && $0.policy.canResize }) else {
            return false
        }

        let area = workarea()
        let gap = 8
        let slotWidth = (area.width - gap) / 2
        let slotHeight = (area.height - gap) / 2
        guard slotWidth > 0, slotHeight > 0 else { return false }

        var placements: [(window: ManagedWindow, width: Int, height: Int, frame: FrameRect)] = []
        for (index, managed) in candidates.enumerated() {
            let metrics = managed.policy.metrics
            let availableWidth = slotWidth - metrics.border * 2
            let availableHeight = slotHeight - metrics.titleHeight - metrics.border * 2
            guard availableWidth > 0, availableHeight > 0 else { return false }
            let size = managed.sizeConstraints.constrain(width: availableWidth, height: availableHeight)
            guard size.width <= availableWidth, size.height <= availableHeight else { return false }

            let layout = FrameLayout(clientWidth: size.width, clientHeight: size.height, metrics: metrics)
            let column = index % 2
            let row = index / 2
            let slotX = area.x + column * (slotWidth + gap)
            let slotY = area.y + row * (slotHeight + gap)
            let x = slotX + (slotWidth - layout.frameWidth) / 2
            let y = slotY + (slotHeight - layout.frameHeight) / 2
            placements.append((managed, size.width, size.height,
                               FrameRect(x: x, y: y, width: layout.frameWidth, height: layout.frameHeight)))
        }

        for placement in placements {
            placement.window.clientWidth = placement.width
            placement.window.clientHeight = placement.height
            _ = applyGeometry(placement.window, frame: placement.frame)
            draw(placement.window)
        }
        return true
    }

    private func updateWorkarea() {
        let area = workarea()
        let values = Array(repeating: [area.x, area.y, area.width, area.height], count: workspaces.count)
            .flatMap { $0 }
        values.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display,
                root,
                netWorkarea,
                Atom(6),
                32,
                0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            )
        }
        for managed in windows.values where managed.restoreGeometry != nil {
            resizeMaximized(managed)
            draw(managed)
        }
    }

    private func readLongs(from window: Window, property: Atom, type: Atom, limit: Int) -> [Int] {
        var actualType: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, window, property, 0, limit, 0, type,
            &actualType, &format, &count, &remaining, &data
        )
        defer { if let data { XFree(data) } }
        guard status == 0, actualType != 0, (type == 0 || actualType == type),
              format == 32, let data else { return [] }
        return data.withMemoryRebound(to: UInt.self, capacity: Int(count)) { pointer in
            (0..<Int(count)).map { Int(pointer[$0] & UInt(UInt32.max)) }
        }
    }

    private func publishWorkspaceProperties() {
        writeCardinal(workspaces.count, to: root, property: netNumberOfDesktops)
        writeCardinal(workspaces.current, to: root, property: netCurrentDesktop)
        let names = (0..<workspaces.count).compactMap { workspaces.name(for: $0) }
        let encoded = Array((names.joined(separator: "\0") + "\0").utf8)
        encoded.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display,
                root,
                netDesktopNames,
                utf8String,
                8,
                0,
                buffer.baseAddress,
                Int32(buffer.count)
            )
        }
        frontPanel?.update(
            workspaces: (0..<workspaces.count).compactMap { workspaces.name(for: $0) },
            current: workspaces.current,
            windows: frontPanelTasks()
        )
    }

    private func frontPanelTasks() -> [FrontPanel.WindowTask] {
        clientListOrder.compactMap { client in
            guard let managed = windows[client], managed.transientFor == nil else { return nil }
            return FrontPanel.WindowTask(
                window: client, title: managed.minimized ? "· \(managed.title)" : managed.title,
                active: managed.active, minimized: managed.minimized
            )
        }
    }

    private func setupFrontPanel() {
        guard applicationIdentity == "dtwm", resources.useFrontPanel else { return }
        let panel = FrontPanel(display: display, root: root, visual: visual, screen: screen)
        frontPanel = panel
        let windowTypes = [Int(netWmWindowTypeDock)]
        windowTypes.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display, panel.window, netWmWindowType, Atom(4), 32, 0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            )
        }
        let screenWidth = Int(XDisplayWidth(display, screen))
        let strut = [0, 0, 0, panel.height]
        let partial = [0, 0, 0, panel.height, 0, 0, 0, 0, 0, 0, 0, screenWidth - 1]
        for (propertyName, values) in [("_NET_WM_STRUT", strut), ("_NET_WM_STRUT_PARTIAL", partial)] {
            let property = XInternAtom(display, propertyName, 0)
            values.withUnsafeBufferPointer { buffer in
                _ = XChangeProperty(
                    display, panel.window, property, Atom(6), 32, 0,
                    buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                    Int32(buffer.count)
                )
            }
        }
        panel.show(
            workspaces: (0..<workspaces.count).compactMap { workspaces.name(for: $0) },
            current: workspaces.current
        )
        registerDesktopWindow(panel.window)
    }

    private func handleFrontPanelButtonPress(_ event: XButtonEvent) -> Bool {
        guard let frontPanel, frontPanel.containsWindow(event.window) else { return false }
        guard let control = frontPanel.control(at: Int(event.x), y: Int(event.y), in: event.window) else {
            return true
        }
        switch control {
        case .rootMenu:
            let menuHeight = (configuration.menus[resources.rootMenu]?.items.count ?? 6) * 24 + 4
            let menuY = max(
                0,
                Int(XDisplayHeight(display, screen)) - frontPanel.height - menuHeight - 4
            )
            openMenu(named: resources.rootMenu, for: nil, at: (x: Int(event.x_root), y: menuY))
        case .version:
            execute(.version, for: nil, timestamp: event.time)
        case .workspace(let index):
            selectWorkspace(index)
        case .window(let client):
            if let managed = windows[client] { activate(managed, timestamp: event.time) }
        case .clock:
            break
        case .launch(let command):
            launch(command)
        case .subpanel(let controls):
            frontPanel.showSubpanel(controls, anchorX: Int(event.x_root))
        case .none:
            break
        }
        return true
    }

    private func selectWorkspace(_ index: Int, activateVisible: Bool = true) {
        if windows.values.contains(where: {
            $0.policy.inputMode == .systemModal && isVisible($0) && !$0.minimized
        }) {
            return
        }
        guard index != workspaces.current, workspaces.select(index) else { return }
        XGrabServer(display)
        defer {
            XUngrabServer(display)
            XFlush(display)
        }
        writeCardinal(workspaces.current, to: root, property: netCurrentDesktop)
        cdeBridge?.publishCurrent(index)
        for managed in windows.values {
            updateVisibility(managed)
        }
        installModalGrab()
        for (workspace, box) in iconBoxes {
            workspace == workspaces.current ? box.show() : box.hide()
        }
        if let activeClient, let active = windows[activeClient], !isVisible(active) {
            active.active = false
            self.activeClient = nil
            XDeleteProperty(display, root, netActiveWindow)
            XSetInputFocus(display, root, 1, 0)
        }
        if activateVisible, let next = windows.values.first(where: { isVisible($0) && !$0.minimized }) {
            activate(next)
        } else if activeClient == nil {
            installActiveColormap()
        }
        frontPanel?.update(
            workspaces: (0..<workspaces.count).compactMap { workspaces.name(for: $0) },
            current: workspaces.current,
            windows: frontPanelTasks()
        )
    }

    private func updateVisibility(_ managed: ManagedWindow) {
        if isVisible(managed) && !managed.minimized {
            XMapWindow(display, managed.client)
            XMapWindow(display, managed.frame)
            managed.icon?.hide()
        } else {
            // Minimized windows are restored from the bottom task list. Keep
            // legacy desktop icons and Icon Box entries out of the workspace.
            managed.icon?.hide()
            XUnmapWindow(display, managed.frame)
        }
    }

    private func removeFromIconBox(_ managed: ManagedWindow) {
        for box in iconBoxes.values {
            box.remove(client: managed.client)
        }
        iconPlaces.removeValue(forKey: managed.client)
    }

    private func isVisible(_ managed: ManagedWindow) -> Bool {
        managed.occupiedWorkspaces == nil
            || managed.occupiedWorkspaces?.contains(workspaces.current) == true
    }

    private func publishWindowWorkspace(_ managed: ManagedWindow) {
        writeCardinal(managed.workspace ?? Int(UInt32.max), to: managed.client, property: netWmDesktop)
        cdeBridge?.publishPresence(for: managed.client, workspaces: managed.occupiedWorkspaces)
    }

    private func readWorkspace(_ client: Window) -> (found: Bool, index: Int?) {
        guard let value = readCardinal(from: client, property: netWmDesktop) else { return (false, nil) }
        if value == Int(UInt32.max) || value == -1 { return (true, nil) }
        guard workspaces.contains(value) else { return (false, nil) }
        return (true, value)
    }

    private func reconcileActiveWindow() {
        guard let activeClient, let active = windows[activeClient], !isVisible(active) else { return }
        active.active = false
        self.activeClient = nil
        XDeleteProperty(display, root, netActiveWindow)
        XSetInputFocus(display, root, 1, 0)
        if let next = bestPreviousFocus(excluding: []) {
            activate(next)
        } else {
            installActiveColormap()
        }
    }

    private func writeCardinal(_ value: Int, to window: Window, property: Atom) {
        var stored = [value]
        stored.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            _ = XChangeProperty(
                display,
                window,
                property,
                Atom(6),
                32,
                0,
                UnsafeMutableRawPointer(base).assumingMemoryBound(to: UInt8.self),
                1
            )
        }
    }

    private func readCardinal(from window: Window, property: Atom) -> Int? {
        var actualType: Atom = 0
        var format: Int32 = 0
        var itemCount: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, window, property, 0, 1, 0, Atom(6),
            &actualType, &format, &itemCount, &remaining, &data
        )
        defer { if let data { XFree(data) } }
        guard status == 0, actualType == Atom(6), format == 32, itemCount == 1, let data else { return nil }
        return data.withMemoryRebound(to: Int.self, capacity: 1) { Int($0[0]) }
    }

    private func readTitle(_ client: Window) -> String {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, client, netWmName, 0, 1024, 0, utf8String,
            &type, &format, &count, &remaining, &data
        )
        if status == 0, format == 8, count > 0, let data {
            defer { XFree(data) }
            return String(decoding: UnsafeBufferPointer(start: data, count: Int(count)), as: UTF8.self)
        }
        if let data { XFree(data) }

        var legacyName: UnsafeMutablePointer<CChar>?
        guard XFetchName(display, client, &legacyName) != 0, let legacyName else { return "" }
        defer { XFree(legacyName) }
        return String(cString: legacyName)
    }

    private func loadSizeHints(for managed: ManagedWindow) {
        var hints = XSizeHints()
        var supplied: Int = 0
        guard XGetWMNormalHints(display, managed.client, &hints, &supplied) != 0 else {
            managed.sizeConstraints = ClientSizeConstraints()
            managed.windowGravity = 1
            return
        }

        let flags = Int(hints.flags)
        managed.windowGravity = flags & (1 << 9) != 0 ? Int(hints.win_gravity) : 1
        let minimumWidth = flags & (1 << 4) != 0 ? Int(hints.min_width) : 1
        let minimumHeight = flags & (1 << 4) != 0 ? Int(hints.min_height) : 1
        let hasBaseSize = flags & (1 << 8) != 0
        managed.sizeConstraints = ClientSizeConstraints(
            minimumWidth: minimumWidth,
            minimumHeight: minimumHeight,
            maximumWidth: flags & (1 << 5) != 0 ? Int(hints.max_width) : nil,
            maximumHeight: flags & (1 << 5) != 0 ? Int(hints.max_height) : nil,
            baseWidth: hasBaseSize ? Int(hints.base_width) : (flags & (1 << 4) != 0 ? minimumWidth : 0),
            baseHeight: hasBaseSize ? Int(hints.base_height) : (flags & (1 << 4) != 0 ? minimumHeight : 0),
            widthIncrement: flags & (1 << 6) != 0 ? Int(hints.width_inc) : 1,
            heightIncrement: flags & (1 << 6) != 0 ? Int(hints.height_inc) : 1,
            minimumAspect: flags & (1 << 7) != 0
                ? AspectRatio(Int(hints.min_aspect.x), Int(hints.min_aspect.y))
                : nil,
            maximumAspect: flags & (1 << 7) != 0
                ? AspectRatio(Int(hints.max_aspect.x), Int(hints.max_aspect.y))
                : nil
        )
        if let maximum = managed.clientResources.maximumClientSize {
            managed.sizeConstraints.maximumWidth = managed.sizeConstraints.maximumWidth.map {
                min($0, max(managed.sizeConstraints.minimumWidth, maximum.width))
            } ?? max(managed.sizeConstraints.minimumWidth, maximum.width)
            managed.sizeConstraints.maximumHeight = managed.sizeConstraints.maximumHeight.map {
                min($0, max(managed.sizeConstraints.minimumHeight, maximum.height))
            } ?? max(managed.sizeConstraints.minimumHeight, maximum.height)
        }
    }

    private func constrainedRestoreGeometry(
        _ geometry: FrameRect,
        metrics: FrameMetrics,
        constraints: ClientSizeConstraints,
        gravity: Int
    ) -> FrameRect {
        let clientWidth = max(1, geometry.width - metrics.border * 2)
        let clientHeight = max(1, geometry.height - metrics.titleHeight - metrics.border * 2)
        let constrained = constraints.constrain(width: clientWidth, height: clientHeight)
        let frameWidth = constrained.width + metrics.border * 2
        let frameHeight = constrained.height + metrics.titleHeight + metrics.border * 2
        return gravityAnchoredFrame(geometry, width: frameWidth, height: frameHeight, gravity: gravity)
    }

    private func gravityAnchoredFrame(_ rect: FrameRect, width: Int, height: Int, gravity: Int) -> FrameRect {
        let deltaX = width - rect.width
        let deltaY = height - rect.height
        let horizontalAnchor: Int
        let verticalAnchor: Int
        switch gravity {
        case 2: horizontalAnchor = 1; verticalAnchor = 0       // North
        case 3: horizontalAnchor = 2; verticalAnchor = 0       // NorthEast
        case 4: horizontalAnchor = 0; verticalAnchor = 1       // West
        case 5: horizontalAnchor = 1; verticalAnchor = 1       // Center
        case 6: horizontalAnchor = 2; verticalAnchor = 1       // East
        case 7: horizontalAnchor = 0; verticalAnchor = 2       // SouthWest
        case 8: horizontalAnchor = 1; verticalAnchor = 2       // South
        case 9: horizontalAnchor = 2; verticalAnchor = 2       // SouthEast
        default: horizontalAnchor = 0; verticalAnchor = 0     // Unmap/NorthWest/Static
        }
        return FrameRect(
            x: rect.x - deltaX * horizontalAnchor / 2,
            y: rect.y - deltaY * verticalAnchor / 2,
            width: width,
            height: height
        )
    }

    private func initialFramePosition(
        client: Window,
        attributes: XWindowAttributes,
        layout: FrameLayout
    ) -> (x: Int32, y: Int32, interactive: Bool) {
        var hints = XSizeHints()
        var supplied: Int = 0
        let hasHints = XGetWMNormalHints(display, client, &hints, &supplied) != 0
        let userPositioned = hasHints && Int(hints.flags) & (1 << 0 | 1 << 2) != 0
        if userPositioned || !resources.clientAutoPlace {
            let gravity = hasHints && Int(hints.flags) & (1 << 9) != 0 ? Int(hints.win_gravity) : 1
            let offset = gravityOffset(gravity, layout: layout, borderWidth: Int(attributes.border_width))
            let x = Int(attributes.x) + (resources.positionIsFrame ? offset.x : 0) - layout.clientX
            let y = Int(attributes.y) + (resources.positionIsFrame ? offset.y : 0) - layout.clientY
            let constrained = resources.positionOnScreen
                ? forceOnScreen(FrameRect(x: x, y: y, width: layout.frameWidth, height: layout.frameHeight))
                : FrameRect(x: x, y: y, width: layout.frameWidth, height: layout.frameHeight)
            return (Int32(constrained.x), Int32(constrained.y), false)
        }

        let occupied = windows.values.compactMap { window -> FrameRect? in
            guard isVisible(window), !window.minimized else { return nil }
            return currentFrameRect(window)
        }
        let placement = WindowPlacement(
            screenWidth: Int(XDisplayWidth(display, screen)),
            screenHeight: Int(XDisplayHeight(display, screen))
        ).cascade(
            width: layout.frameWidth,
            height: layout.frameHeight,
            occupied: occupied
        )
        let constrained = resources.positionOnScreen
            ? forceOnScreen(placement)
            : placement
        return (Int32(constrained.x), Int32(constrained.y), resources.interactivePlacement)
    }

    private func forceOnScreen(_ rect: FrameRect) -> FrameRect {
        let screenWidth = Int(XDisplayWidth(display, screen))
        let screenHeight = Int(XDisplayHeight(display, screen))
        return FrameRect(
            x: min(max(0, rect.x), max(0, screenWidth - rect.width)),
            y: min(max(0, rect.y), max(0, screenHeight - rect.height)),
            width: rect.width,
            height: rect.height
        )
    }

    private func gravityOffset(
        _ gravity: Int, layout: FrameLayout, borderWidth: Int
    ) -> (x: Int, y: Int) {
        guard (0...10).contains(gravity) else { return (0, 0) }
        let right = -layout.clientX + 2 * borderWidth
        let middleY = borderWidth + (layout.clientY - layout.clientX) / 2
        switch gravity {
        case 2: return (borderWidth, layout.clientY)
        case 3: return (right, layout.clientY)
        case 4: return (layout.clientX, middleY)
        case 5: return (0, 0)
        case 6: return (right, middleY)
        case 7: return (layout.clientX, right)
        case 8: return (borderWidth, right)
        case 9: return (right, right)
        default: return (layout.clientX, layout.clientY)
        }
    }

    private func feedbackOption(for mode: DragOperation.Mode) -> MwmFeedbackOptions {
        if case .resize = mode { return .resize }
        return .move
    }

    private func showFeedback(
        for managed: ManagedWindow,
        geometry: FrameRect,
        option: MwmFeedbackOptions = .all
    ) {
        guard resources.showFeedbackOptions.contains(option) else { return }
        let metrics = managed.policy.metrics
        feedback.show(
            x: geometry.x,
            y: geometry.y,
            width: geometry.width - metrics.border * 2,
            height: geometry.height - metrics.titleHeight - metrics.border * 2,
            screenWidth: Int(XDisplayWidth(display, screen)),
            screenHeight: Int(XDisplayHeight(display, screen))
        )
    }

    private func loadColormapWindows(for managed: ManagedWindow) {
        let values = readLongs(
            from: managed.client,
            property: wmColormapWindows,
            type: Atom(33),
            limit: 256
        ).map(Window.init(truncatingIfNeeded:))
        let updated = values.isEmpty ? [managed.client] : values
        updateColormapSubscriptions(for: managed, new: updated)
        managed.colormapWindows = updated
        managed.colormapIndex = min(managed.colormapIndex, managed.colormapWindows.count - 1)
        if colormapFocusClient == managed.client {
            installActiveColormap()
        }
    }

    private func updateColormapSubscriptions(
        for managed: ManagedWindow,
        new: [Window]
    ) {
        let previous = managed.observedColormapWindows
        let current = Set(new).subtracting([managed.client])
        var observed = previous.intersection(current)
        for window in previous.subtracting(current) {
            guard let subscription = colormapSubscriptions[window] else { continue }
            if subscription.count > 1 {
                colormapSubscriptions[window] = (subscription.count - 1, subscription.addedMask)
            } else {
                colormapSubscriptions.removeValue(forKey: window)
                guard subscription.addedMask, windows[window] == nil else { continue }
                var attributes = XWindowAttributes()
                if XGetWindowAttributes(display, window, &attributes) != 0 {
                    XSelectInput(display, window, attributes.your_event_mask & ~XEventMask.colormapChange)
                }
            }
        }
        for window in current.subtracting(previous) {
            if let subscription = colormapSubscriptions[window] {
                colormapSubscriptions[window] = (subscription.count + 1, subscription.addedMask)
                observed.insert(window)
                continue
            }
            var attributes = XWindowAttributes()
            guard XGetWindowAttributes(display, window, &attributes) != 0 else {
                report("cannot subscribe to colormap changes for window \(window)")
                continue
            }
            let addedMask = attributes.your_event_mask & XEventMask.colormapChange == 0
            if addedMask {
                XSelectInput(display, window, attributes.your_event_mask | XEventMask.colormapChange)
            }
            colormapSubscriptions[window] = (1, addedMask)
            observed.insert(window)
        }
        managed.observedColormapWindows = observed
    }

    private func handleColormapNotify(_ event: XColormapEvent) {
        guard let colormapFocusClient, let managed = windows[colormapFocusClient],
              managed.colormapWindows.contains(event.window) || event.window == managed.client else {
            return
        }
        installActiveColormap()
    }

    private var colormapFocusClient: Window? {
        focusConfiguration.colormap == .pointer ? pointerColormapClient : activeClient
    }

    private func installActiveColormap() {
        guard let colormapFocusClient, let managed = windows[colormapFocusClient],
              !managed.minimized, isVisible(managed) else {
            XInstallColormap(display, XDefaultColormap(display, screen))
            return
        }
        let windowsInPriorityOrder: [Window]
        if managed.colormapWindows.isEmpty {
            windowsInPriorityOrder = [managed.client]
        } else {
            // Match WmColormap.c: install windows before the selected index,
            // then wrap from the end back through the selected window.
            let start = min(max(0, managed.colormapIndex), managed.colormapWindows.count - 1)
            windowsInPriorityOrder = Array(managed.colormapWindows[..<start].reversed())
                + Array(managed.colormapWindows[start...].reversed())
        }
        var installed: Set<Colormap> = []
        for window in windowsInPriorityOrder {
            var attributes = XWindowAttributes()
            guard XGetWindowAttributes(display, window, &attributes) != 0 else {
                report("cannot determine colormap for window \(window)")
                continue
            }
            guard attributes.colormap != 0 else {
                report("window \(window) has no usable colormap")
                continue
            }
            if installed.insert(attributes.colormap).inserted {
                XInstallColormap(display, attributes.colormap)
            }
        }
        if installed.isEmpty {
            XInstallColormap(display, XDefaultColormap(display, screen))
        }
    }

    private func cycleColormap(for managed: ManagedWindow, backward: Bool) {
        guard !managed.colormapWindows.isEmpty else { return }
        let count = managed.colormapWindows.count
        managed.colormapIndex = (managed.colormapIndex + (backward ? count - 1 : 1)) % count
        if colormapFocusClient == managed.client {
            installActiveColormap()
        }
    }

    private func showIcon(for managed: ManagedWindow) {
        // This desktop uses the bottom task list as the single place to find
        // minimized windows. Do not create legacy desktop icons or a separate
        // CDE Icon Box; the task button remains available to restore the client.
        managed.icon?.hide()
    }

    private func loadWMHints(for managed: ManagedWindow, applyInitialState: Bool = false) {
        let namedImage = managed.clientResources.clientIconImage
        let previousPixmap = managed.iconPixmap
        let previousMask = managed.iconMask
        managed.iconPixmap = 0
        managed.iconMask = 0
        if let hints = XGetWMHints(display, managed.client) {
            defer { XFree(hints) }
            let flags = Int(hints.pointee.flags)
            if applyInitialState, flags & (1 << 1) != 0 {
                let initialState = Int(hints.pointee.initial_state)
                if initialState == 3 {
                    managed.minimized = true
                } else if initialState == 1 && managed.minimized && windows[managed.client] != nil {
                    activate(managed)
                }
            }

            if managed.clientResources.useClientIcon || namedImage == nil {
                managed.iconPixmap = flags & (1 << 2) != 0 ? hints.pointee.icon_pixmap : 0
                managed.iconMask = flags & (1 << 5) != 0 ? hints.pointee.icon_mask : 0
            }
            if flags & (1 << 4) != 0 {
                managed.iconX = Int(hints.pointee.icon_x)
                managed.iconY = Int(hints.pointee.icon_y)
            }
        }
        if managed.iconPixmap != 0 && !validClientIcon(managed.iconPixmap) {
            report("invalid or unsupported client icon pixmap for window \(managed.client)")
            managed.iconPixmap = 0
            managed.iconMask = 0
        }
        if managed.iconPixmap == 0, let namedImage {
            if let bitmap = iconBitmapCache?.bitmap(named: namedImage) {
                let minimum = resources.iconImageMinimum ?? (16, 16)
                if Int(bitmap.width) >= minimum.width, Int(bitmap.height) >= minimum.height {
                    managed.iconPixmap = bitmap.pixmap
                    managed.iconMask = bitmap.mask
                } else {
                    report("icon image \(namedImage) is smaller than iconImageMinimum")
                }
            } else {
                report("cannot load icon image \(namedImage)")
            }
        }
        guard managed.iconPixmap != previousPixmap || managed.iconMask != previousMask else { return }
        if let icon = managed.icon {
            clientForIcon.removeValue(forKey: icon.window)
            icon.close()
            managed.icon = nil
        }
        if managed.minimized, windows[managed.client] != nil { showIcon(for: managed) }
    }

    private func validClientIcon(_ pixmap: Pixmap) -> Bool {
        var sourceRoot: Window = 0
        var x: Int32 = 0
        var y: Int32 = 0
        var width: UInt32 = 0
        var height: UInt32 = 0
        var border: UInt32 = 0
        var sourceDepth: UInt32 = 0
        let minimum = resources.iconImageMinimum ?? (16, 16)
        return XGetGeometry(
            display, pixmap, &sourceRoot, &x, &y, &width, &height, &border, &sourceDepth
        ) != 0 && sourceRoot == root
            && Int(width) >= minimum.width && Int(height) >= minimum.height
            && (sourceDepth == 1 || sourceDepth == UInt32(depth))
    }

    private func loadWorkspaceHints(for managed: ManagedWindow) {
        let values = readLongs(
            from: managed.client,
            property: dtWorkspaceHints,
            type: dtWorkspaceHints,
            limit: 256
        )
        guard values.count >= 4 else { return }
        let flags = values[1]
        let workspaceFlags = values[2]
        let count = max(0, values[3])
        if flags & 1 != 0, workspaceFlags & 1 != 0 {
            applyWorkspacePresence(nil, to: managed)
        } else if flags & 2 != 0, values.count >= 4 + count, let bridge = cdeBridge {
            let occupied = Set(values[4..<(4 + count)].compactMap {
                bridge.workspaceIndex(for: Atom(truncatingIfNeeded: $0))
            })
            applyWorkspacePresence(occupied, to: managed)
        }
    }

    /// CDE workspace membership changes operate on a transient tree. An empty
    /// explicit membership falls back to the active workspace, matching
    /// ProcessWorkspaceHints; nil denotes the persistent/all-workspaces case.
    private func applyWorkspacePresence(_ selection: Set<Int>?, to managed: ManagedWindow) {
        let normalized: Set<Int>? = selection.map { requested in
            let valid = Set(requested.filter(workspaces.contains))
            return valid.isEmpty ? Set([workspaces.current]) : valid
        }
        let family = windows[managed.client] == nil
            ? [managed]
            : transientTree(of: transientLeader(of: managed))
        for member in family {
            member.occupiedWorkspaces = normalized
            member.workspace = normalized.map {
                $0.contains(workspaces.current) ? workspaces.current : ($0.min() ?? workspaces.current)
            }
            member.hasExplicitWorkspace = true
            publishWindowWorkspace(member)
            updateVisibility(member)
            if member.minimized { showIcon(for: member) }
        }
        reconcileActiveWindow()
    }

    private func readMotifPolicy(
        _ client: Window,
        isTransient: Bool,
        resources: MwmResources? = nil
    ) -> MotifWindowPolicy {
        let property = readLongs(from: client, property: motifWmHints, type: motifWmHints, limit: 5)
        let effective = resources ?? self.resources
        let systemModalAllowed = !windows.values.contains {
            $0.client != client && $0.policy.inputMode == .systemModal
        }
        return MotifWindowPolicy(
            property: property,
            isTransient: isTransient,
            systemModalAllowed: systemModalAllowed,
            resourceFunctions: MotifWindowPolicy.resourceFunctions(effective.clientFunctions),
            resourceDecorations: MotifWindowPolicy.resourceDecorations(effective.clientDecoration),
            frameBorderWidth: effective.frameBorderWidth,
            resizeBorderWidth: effective.resizeBorderWidth
        )
    }

    private func updateMotifPolicy(_ managed: ManagedWindow) {
        let frame = currentFrameRect(managed)
        let oldLayout = managed.layout
        let transient = readTransientFor(managed.client)
        managed.clientResources = readClientResources(managed.client)
        managed.policy = readMotifPolicy(
            managed.client,
            isTransient: transient.isTransient,
            resources: managed.clientResources
        )
        managed.transientFor = managed.policy.inputMode == .systemModal
            ? nil
            : validTransientParent(transient.parent, for: managed.client)
        let newLayout = managed.layout
        let newFrame = FrameRect(
            x: frame.x + oldLayout.clientX - newLayout.clientX,
            y: frame.y + oldLayout.clientY - newLayout.clientY,
            width: newLayout.frameWidth,
            height: newLayout.frameHeight
        )
        applyGeometry(managed, frame: newFrame)
        installModalGrab()
        publishWindowState(managed)
        publishAllowedActions(managed)
        publishFrameExtents(managed)
        draw(managed)
    }

    private func readClientResources(_ client: Window) -> MwmResources {
        var hints = XClassHint()
        var instance = "defaults"
        var className = "defaults"
        if XGetClassHint(display, client, &hints) != 0 {
            if let resName = hints.res_name { instance = String(cString: resName) }
            if let resClass = hints.res_class { className = String(cString: resClass) }
            if let resName = hints.res_name { XFree(resName) }
            if let resClass = hints.res_class { XFree(resClass) }
        }
        var effectiveDatabase = ResourceDatabase(resourceDatabase)
        effectiveDatabase.merge(commandLineResourceDatabase)
        var clientResources = MwmResources()
        clientResources.merge(environment: ProcessInfo.processInfo.environment)
        clientResources.merge(
            effectiveDatabase,
            screen: Int(screen),
            screenName: resources.screenNames[Int(screen)],
            client: (instance, className),
            applicationName: applicationName,
            applicationIdentity: applicationIdentity
        )
        return clientResources
    }

    private func readTransientFor(_ client: Window) -> (isTransient: Bool, parent: Window?) {
        var parent: Window = 0
        guard XGetTransientForHint(display, client, &parent) != 0 else { return (false, nil) }
        return (true, parent != 0 && parent != client && parent != root ? parent : nil)
    }

    private func validTransientParent(_ parent: Window?, for client: Window) -> Window? {
        var current = parent
        var visited: Set<Window> = [client]
        while let window = current {
            guard visited.insert(window).inserted else {
                report("ignoring cyclic WM_TRANSIENT_FOR relationship for window \(client)")
                return nil
            }
            guard windowAttributes(for: window) != nil else { return nil }
            current = readTransientFor(window).parent
        }
        return parent
    }

    /// Re-evaluate the whole graph when a parent is mapped or a transient hint
    /// changes. This handles children mapped before their parent and rejects
    /// cycles even when one link belonged to a not-yet-managed client.
    private func resolveTransientRelationships() {
        var changed = false
        for managed in windowOrder.compactMap({ windows[$0] }) {
            let hint = readTransientFor(managed.client)
            let parent = managed.policy.inputMode == .systemModal
                ? nil
                : validTransientParent(hint.parent, for: managed.client)
            if managed.transientFor != parent {
                managed.transientFor = parent
                changed = true
            }
            if !managed.hasExplicitWorkspace, let parent, let leader = windows[parent],
               managed.workspace != leader.workspace {
                managed.workspace = leader.workspace
                managed.occupiedWorkspaces = managed.workspace.map { Set([$0]) }
                publishWindowWorkspace(managed)
                updateVisibility(managed)
                changed = true
            }
        }
        guard changed else { return }
        installModalGrab()
        reconcileActiveWindow()
    }

    private func transientLeader(of managed: ManagedWindow) -> ManagedWindow {
        var leader = managed
        var visited: Set<Window> = [managed.client]
        while let parent = leader.transientFor,
              visited.insert(parent).inserted,
              let next = windows[parent] {
            leader = next
        }
        return leader
    }

    private func transientTree(of managed: ManagedWindow) -> [ManagedWindow] {
        var result: [ManagedWindow] = []
        var pending = [managed.client]
        var visited: Set<Window> = []
        while let client = pending.popLast() {
            guard visited.insert(client).inserted, let member = windows[client] else { continue }
            result.append(member)
            let children = windows.values
                .filter { $0.transientFor == client }
                .sorted { $0.client < $1.client }
                .map(\.client)
            pending.append(contentsOf: children.reversed())
        }
        return result
    }

    private func focusTarget(allowing requested: ManagedWindow) -> ManagedWindow {
        if let systemModal = windowOrder.reversed().compactMap({ windows[$0] }).first(where: {
            $0.policy.inputMode == .systemModal && !$0.minimized && isVisible($0) && canReceiveFocus($0)
        }) {
            if transientTree(of: systemModal).contains(where: { $0.client == requested.client }) {
                return requested
            }
            return systemModal
        }

        let requestedLeader = transientLeader(of: requested)
        let requestedTree = Set(transientTree(of: requestedLeader).map(\.client))
        let modalWindows = windowOrder.reversed().compactMap { windows[$0] }.filter {
            requestedTree.contains($0.client)
                && !$0.minimized
                && isVisible($0)
                && canReceiveFocus($0)
                && ($0.policy.inputMode == .primaryApplicationModal
                    || $0.policy.inputMode == .fullApplicationModal)
        }
        for modal in modalWindows {
            if modal.policy.inputMode == .fullApplicationModal {
                let allowed = Set(transientTree(of: modal).map(\.client))
                if !allowed.contains(requested.client) { return modal }
            } else {
                var ancestor = modal.transientFor
                var visited: Set<Window> = [modal.client]
                while let client = ancestor, visited.insert(client).inserted {
                    if client == requested.client { return modal }
                    ancestor = windows[client]?.transientFor
                }
            }
        }
        return requested
    }

    private func bestPreviousFocus(excluding excluded: Set<Window>) -> ManagedWindow? {
        let candidates = windows.values.filter {
            !$0.minimized
                && isVisible($0)
                && canReceiveFocus($0)
                && !excluded.contains($0.client)
                && focusTarget(allowing: $0) === $0
        }
        return candidates.max { $0.focusPriority < $1.focusPriority }
    }

    private func installClientButtonGrabs(_ client: Window) {
        XGrabButton(
            display, 1, 1 << 15, client, 0,
            UInt32(XEventMask.buttonPress | XEventMask.buttonRelease), 0, 1, 0, 0
        )
        for button in Set(configuration.buttonBindings.filter {
            $0.button != 1 && !$0.contexts.intersection([.window, .client]).isEmpty
        }.map(\.button)) {
            XGrabButton(
                display, UInt32(button), 1 << 15, client, 0,
                UInt32(XEventMask.buttonPress | XEventMask.buttonRelease), 0, 1, 0, 0
            )
        }
    }

    private func installModalGrab() {
        let anyModifier = UInt32(1 << 15)
        for window in modalGrabWindows {
            XUngrabButton(display, 0, anyModifier, window)
            if windows[window] != nil { installClientButtonGrabs(window) }
        }
        modalGrabWindows.removeAll()
        for candidate in windows.values where isVisible(candidate) && !candidate.minimized
            && focusTarget(allowing: candidate) !== candidate {
            for window in [candidate.frame, candidate.client] {
                XGrabButton(
                    display, 0, anyModifier, window, 0,
                    UInt32(XEventMask.buttonPress), 1, 1, 0, 0
                )
                modalGrabWindows.insert(window)
            }
        }
    }

    private func restack(
        _ managed: [ManagedWindow],
        relativeTo sibling: ManagedWindow?,
        below: Bool
    ) {
        let unique = managed.reduce(into: [ManagedWindow]()) { result, window in
            if !result.contains(where: { $0.client == window.client }) { result.append(window) }
        }.filter { isVisible($0) && !$0.minimized && $0.client != sibling?.client }
        if let sibling {
            // Each request is relative to the preceding window. For a Below
            // stack, reverse the order so descendants remain above parents.
            let ordered = below ? Array(unique.reversed()) : unique
            var previous = sibling.frame
            for member in ordered {
                var changes = XWindowChanges()
                changes.sibling = previous
                changes.stack_mode = below ? Int32(1) : Int32(0)
                XConfigureWindow(display, member.frame, UInt32(1 << 5 | 1 << 6), &changes)
                previous = member.frame
            }
        } else {
            // XRestackWindows takes a top-to-bottom list. transientTree is
            // parent-first, so reverse it to keep each transient above its
            // parent while raising the complete family.
            var frames = unique.reversed().map(\.frame)
            frames.withUnsafeMutableBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                XRestackWindows(display, base, Int32(buffer.count))
            }
        }
        publishClientStackingList()
    }

    private func moveWindowsToStackEnd(_ clients: [Window]) {
        for client in clients {
            windowOrder.removeAll { $0 == client }
            windowOrder.append(client)
        }
    }

    private func repairPointerFocus() {
        guard focusConfiguration.keyboard == .pointer || focusConfiguration.colormap == .pointer else {
            return
        }
        var rootReturn: Window = 0
        var child: Window = 0
        var rootX: Int32 = 0
        var rootY: Int32 = 0
        var childX: Int32 = 0
        var childY: Int32 = 0
        var mask: UInt32 = 0
        guard XQueryPointer(
            display, root, &rootReturn, &child, &rootX, &rootY, &childX, &childY, &mask
        ) != 0 else { return }
        let client = clientForFrame[child] ?? clientForIcon[child] ?? child
        let managed = windows[client]
        if focusConfiguration.colormap == .pointer {
            pointerColormapClient = managed?.client
            installActiveColormap()
        }
        if focusConfiguration.keyboard == .pointer, let managed {
            activate(managed, timestamp: lastUserTime)
        }
    }

    private func raiseTransientFamily(_ managed: ManagedWindow) {
        var ancestors: [ManagedWindow] = []
        var current = managed.transientFor
        var visited: Set<Window> = [managed.client]
        while let parent = current, visited.insert(parent).inserted, let leader = windows[parent] {
            ancestors.append(leader)
            current = leader.transientFor
        }
        let tree = ancestors.reversed().filter { isVisible($0) && !$0.minimized }
            + [managed]
            + transientTree(of: managed).dropFirst()
        restack(tree, relativeTo: nil, below: false)
        moveWindowsToStackEnd(tree.map(\.client))
    }

    private func lowerTransientFamily(_ managed: ManagedWindow) {
        let leader = transientLeader(of: managed)
        let family = transientTree(of: leader).filter { isVisible($0) && !$0.minimized }
        for member in family.reversed() { XLowerWindow(display, member.frame) }
        let familyClients = Set(family.map(\.client))
        windowOrder.removeAll { familyClients.contains($0) }
        windowOrder.insert(contentsOf: family.map(\.client), at: 0)
        publishClientStackingList()
    }

    private func raiseTransientWindows(of client: Window) {
        guard let managed = windows[client] else { return }
        restack(transientTree(of: managed).dropFirst().map { $0 }, relativeTo: managed, below: false)
    }

    private func handleKeyPress(_ event: XKeyEvent) {
        let modifiers = normalizedButtonModifiers(event.state)
        lastUserTime = event.time
        if let popupMenu {
            let keysym = XKeycodeToKeysym(display, KeyCode(truncatingIfNeeded: event.keycode), 0)
            if keysym == XStringToKeysym("Escape") {
                closePopupMenu()
            } else if keysym == XStringToKeysym("Up") {
                popupMenu.selectNext(backward: true)
            } else if keysym == XStringToKeysym("Down") {
                popupMenu.selectNext(backward: false)
            } else if keysym == XStringToKeysym("Return") || keysym == XStringToKeysym("KP_Enter") {
                if let item = popupMenu.selectedItem() {
                    performPopupItem(item, timestamp: event.time)
                }
            } else if let keyName = XKeysymToString(keysym) {
                let mnemonic = String(cString: keyName)
                if let item = popupMenu.item(acceleratorKey: mnemonic, modifiers: modifiers) {
                    performPopupItem(item, timestamp: event.time)
                } else if mnemonic.count == 1, let item = popupMenu.item(mnemonic: mnemonic) {
                    performPopupItem(item, timestamp: event.time)
                }
            }
            return
        }
        if drag != nil {
            handleConfigurationKey(event)
            return
        }
        let target = activeClient.flatMap { windows[$0] }
        let activeConfiguration = configuration.selecting(
            keyBindings: resources.keyBindings,
            buttonBindings: resources.buttonBindings,
            windowMenu: target?.clientResources.clientWindowMenu ?? resources.windowMenu
        )
        guard let binding = activeConfiguration.keyBindings.first(where: {
            $0.modifiers == modifiers
                && UInt32(XKeysymToKeycode(display, XStringToKeysym($0.key))) == event.keycode
                && matchingContext($0.contexts, managed: target, window: event.window)
        }) else { return }
        execute(binding.action, for: target, timestamp: event.time)
    }

    private func handleConfigurationKey(_ event: XKeyEvent) {
        guard var drag, let managed = windows[drag.client] else { return }
        let key = XKeycodeToKeysym(display, KeyCode(truncatingIfNeeded: event.keycode), 0)
        if key == XStringToKeysym("Escape") {
            restoreDragGeometry(drag, managed: managed)
            self.drag = nil
            feedback.hide()
            XUngrabPointer(display, event.time)
            if drag.interactivePlacement { XUngrabKeyboard(display, event.time) }
            return
        }
        if key == XStringToKeysym("Return") {
            commitDragGeometry(drag, managed: managed)
            self.drag = nil
            feedback.hide()
            XUngrabPointer(display, event.time)
            if drag.interactivePlacement { XUngrabKeyboard(display, event.time) }
            return
        }
        if drag.interactivePlacement && key == XStringToKeysym("space") {
            switch drag.mode {
            case .move:
                drag.mode = .resize(ResizeEdges(left: false, right: true, top: false, bottom: true))
                drag.initial = drag.latest
                drag.startRootX = drag.latest.maxX - 1
                drag.startRootY = drag.latest.maxY - 1
                if resources.enableWarp {
                    XWarpPointer(
                        display, 0, root, 0, 0, 0, 0,
                        Int32(drag.startRootX), Int32(drag.startRootY)
                    )
                }
            case .resize:
                drag.mode = .move
                drag.initial = drag.latest
                var rootWindow: Window = 0
                var child: Window = 0
                var rootX: Int32 = 0
                var rootY: Int32 = 0
                var childX: Int32 = 0
                var childY: Int32 = 0
                var mask: UInt32 = 0
                if XQueryPointer(
                    display, root, &rootWindow, &child, &rootX, &rootY,
                    &childX, &childY, &mask
                ) != 0 {
                    drag.startRootX = Int(rootX)
                    drag.startRootY = Int(rootY)
                }
            }
            self.drag = drag
            showFeedback(for: managed, geometry: drag.latest, option: feedbackOption(for: drag.mode))
            return
        }
        let amount = drag.interactivePlacement
            ? (event.state & UInt32(1 << 2) != 0
                ? max(1, Int(XDisplayWidth(display, screen)) / 20)
                : 1)
            : (event.state & UInt32(1 << 2) != 0 ? 20 : 1)
        var x = 0
        var y = 0
        if key == XStringToKeysym("Left") { x = -amount }
        if key == XStringToKeysym("Right") { x = amount }
        if key == XStringToKeysym("Up") { y = -amount }
        if key == XStringToKeysym("Down") { y = amount }
        guard x != 0 || y != 0 else { return }
        let current = resources.moveOpaque ? currentFrameRect(managed) : drag.latest
        switch drag.mode {
        case .move:
            let newRect = FrameRect(
                x: current.x + x,
                y: current.y + y,
                width: current.width,
                height: current.height
            )
            if resources.moveOpaque { applyGeometry(managed, frame: newRect) }
            drag.latest = newRect
            reanchorInteractivePlacement(&drag)
            self.drag = drag
            showFeedback(for: managed, geometry: newRect, option: .move)
        case .resize(let edges):
            let metrics = managed.policy.metrics
            let resized = FrameGeometry.resized(
                from: current,
                deltaX: x,
                deltaY: y,
                edges: edges,
                minimumWidth: managed.sizeConstraints.minimumWidth + metrics.border * 2,
                minimumHeight: managed.sizeConstraints.minimumHeight + metrics.titleHeight + metrics.border * 2
            )
            let constrained = managed.sizeConstraints.constrain(
                width: resized.width - metrics.border * 2,
                height: resized.height - metrics.titleHeight - metrics.border * 2
            )
            let final = FrameRect(
                x: edges.left ? resized.maxX - constrained.width - metrics.border * 2 : resized.x,
                y: edges.top
                    ? resized.maxY - constrained.height - metrics.titleHeight - metrics.border * 2
                    : resized.y,
                width: constrained.width + metrics.border * 2,
                height: constrained.height + metrics.titleHeight + metrics.border * 2
            )
            if resources.moveOpaque {
                managed.clientWidth = constrained.width
                managed.clientHeight = constrained.height
                applyGeometry(managed, frame: final)
                draw(managed)
            }
            drag.latest = final
            reanchorInteractivePlacement(&drag)
            self.drag = drag
            showFeedback(for: managed, geometry: final, option: .resize)
        }
    }

    private func commitDragGeometry(_ operation: DragOperation, managed: ManagedWindow) {
        guard !resources.moveOpaque else { return }
        let metrics = managed.policy.metrics
        managed.clientWidth = max(1, operation.latest.width - metrics.border * 2)
        managed.clientHeight = max(
            1,
            operation.latest.height - metrics.titleHeight - metrics.border * 2
        )
        applyGeometry(managed, frame: operation.latest)
        draw(managed)
    }

    private func reanchorInteractivePlacement(_ operation: inout DragOperation) {
        guard operation.interactivePlacement else { return }
        switch operation.mode {
        case .move:
            operation.startRootX = operation.latest.x
            operation.startRootY = operation.latest.y
        case .resize:
            operation.startRootX = operation.latest.maxX - 1
            operation.startRootY = operation.latest.maxY - 1
        }
        operation.initial = operation.latest
        if resources.enableWarp {
            XWarpPointer(
                display, 0, root, 0, 0, 0, 0,
                Int32(operation.startRootX), Int32(operation.startRootY)
            )
        }
    }

    private func restoreDragGeometry(_ operation: DragOperation, managed: ManagedWindow) {
        let metrics = managed.policy.metrics
        managed.clientWidth = max(1, operation.origin.width - metrics.border * 2)
        managed.clientHeight = max(
            1,
            operation.origin.height - metrics.titleHeight - metrics.border * 2
        )
        applyGeometry(managed, frame: operation.origin)
        draw(managed)
    }

    private func matchingContext(
        _ contexts: MwmContext,
        managed: ManagedWindow?,
        window: Window
    ) -> Bool {
        if window == root {
            if contexts.contains(.root) { return true }
            guard let managed else { return false }
            return managed.minimized
                ? contexts.contains(.icon)
                : contexts.contains(.window)
        }
        guard let managed else { return false }
        if window == managed.client {
            return contexts.contains(.window) || contexts.contains(.client)
        }
        guard window == managed.frame else { return false }
        return contexts.contains(.window) || contexts.contains(.frame)
            || contexts.contains(.title) || contexts.contains(.system)
            || contexts.contains(.minimize) || contexts.contains(.maximize)
            || contexts.contains(.resize)
    }

    private func frameContext(for event: XButtonEvent, managed: ManagedWindow) -> MwmContext {
        let x = Int(event.x)
        let y = Int(event.y)
        if let control = managed.layout.control(at: x, y: y), managed.policy.shows(control) {
            switch control {
            case .minimize: return .minimize
            case .maximize: return .maximize
            case .close: return .system
            }
        }
        let metrics = managed.policy.metrics
        if y >= metrics.border, y < metrics.border + metrics.titleHeight { return .title }
        if x < metrics.resizeBorder || x >= managed.layout.frameWidth - metrics.resizeBorder
            || y < metrics.resizeBorder || y >= managed.layout.frameHeight - metrics.resizeBorder {
            return .resize
        }
        return .frame
    }

    private func execute(_ action: MwmAction, for managed: ManagedWindow?, timestamp: Time) {
        switch action {
        case .nextKey(let group):
            cycleFocus(backward: false, timestamp: timestamp, group: group)
        case .previousKey(let group):
            cycleFocus(backward: true, timestamp: timestamp, group: group)
        case .nextWorkspace:
            selectWorkspace((workspaces.current + 1) % workspaces.count)
        case .previousWorkspace:
            selectWorkspace((workspaces.current + workspaces.count - 1) % workspaces.count)
        case .goToWorkspace(let name):
            if let index = workspaces.index(named: name) ?? cdeBridge?.workspaceIndex(named: name) {
                selectWorkspace(index)
            } else {
                report("unknown workspace in f.goto_workspace: \(name)")
            }
        case .createWorkspace(let name):
            let workspaceName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Workspace \(workspaces.count + 1)" : name
            guard workspaces.count < WorkspaceState.maximumCount else {
                report("cannot create workspace: maximum of \(WorkspaceState.maximumCount) reached")
                return
            }
            guard workspaces.create(named: workspaceName) != nil else {
                report("cannot create workspace with duplicate or empty name: \(workspaceName)")
                return
            }
            publishWorkspaceProperties()
            updateWorkarea()
            rebuildWorkspaceBridge()
        case .deleteWorkspace(let name):
            let index = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? workspaces.current : (workspaces.index(named: name) ?? cdeBridge?.workspaceIndex(named: name))
            guard let index, workspaces.count > 1 else {
                report("cannot delete workspace: \(name)")
                return
            }
            deleteWorkspace(at: index)
        case .changeWorkspaceTitle(let specification):
            let parts = specification.split(separator: "=", maxSplits: 1).map {
                String($0).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let index: Int
            let title: String
            if parts.count == 2, let namedIndex = workspaces.index(named: parts[0]) {
                index = namedIndex
                title = parts[1]
            } else {
                index = workspaces.current
                title = specification
            }
            guard workspaces.rename(at: index, to: title) else {
                report("cannot change workspace title: \(specification)")
                return
            }
            publishWorkspaceProperties()
            rebuildWorkspaceBridge()
        case .workspacePresence:
            guard let managed else {
                report("f.workspace_presence requires a client window")
                return
            }
            showWorkspacePresence(for: managed)
        case .rename:
            guard let managed else {
                report("f.rename requires a client window")
                return
            }
            showInstantTitleDialog(for: transientLeader(of: managed))
        case .version:
            if versionDialog == nil {
                versionDialog = VersionDialog(display: display, root: root, visual: visual)
            }
            versionDialog?.show(
                screenWidth: Int(XDisplayWidth(display, screen)),
                screenHeight: Int(XDisplayHeight(display, screen))
            )
        case .occupyAllWorkspaces:
            if let managed {
                applyWorkspacePresence(nil, to: managed)
            }
        case .removeFromWorkspace:
            if let managed {
                for member in transientTree(of: transientLeader(of: managed)) {
                    var occupied = member.occupiedWorkspaces ?? Set(0..<workspaces.count)
                    guard occupied.count > 1 else { continue }
                    occupied.remove(workspaces.current)
                    member.occupiedWorkspaces = occupied
                    member.workspace = occupied.contains(workspaces.current)
                        ? workspaces.current : occupied.min()
                    member.hasExplicitWorkspace = true
                    publishWindowWorkspace(member)
                    updateVisibility(member)
                }
                reconcileActiveWindow()
            }
        case .lower(let argument):
            if let target = functionWindowTarget(argument, fallback: managed) {
                lowerTransientFamily(target)
            }
        case .raise(let argument):
            if let target = functionWindowTarget(argument, fallback: managed) {
                raiseTransientFamily(target)
            }
        case .raiseLower:
            if let managed {
                var rootReturn: Window = 0
                var parentReturn: Window = 0
                var children: UnsafeMutablePointer<Window>?
                var count: UInt32 = 0
                if XQueryTree(display, root, &rootReturn, &parentReturn, &children, &count) != 0,
                   let children {
                    defer { XFree(children) }
                    let top = (0..<Int(count)).reversed().first {
                        clientForFrame[children[$0]] != nil
                    }
                    if top.map({ children[$0] }) == managed.frame {
                        lowerTransientFamily(managed)
                    } else {
                        raiseTransientFamily(managed)
                    }
                }
            }
        case .kill:
            if let managed { requestClose(managed) }
        case .restore:
            if let managed { restore(managed) }
        case .minimize:
            if let managed { minimize(managed) }
        case .maximize:
            if let managed { maximize(managed) }
        case .normalize:
            if let managed { restore(managed) }
        case .normalizeAndRaise(let argument):
            if let target = functionWindowTarget(argument, fallback: managed) {
                if target.minimized {
                    _ = deiconify(target)
                    if resources.deiconifyKeyFocus { activate(target, timestamp: timestamp) }
                } else {
                    restoreGeometry(target)
                    raiseTransientFamily(target)
                    if resources.raiseKeyFocus { activate(target, timestamp: timestamp) }
                }
            }
        case .restoreAndRaise:
            if let managed {
                if managed.minimized {
                    _ = deiconify(managed)
                    if resources.deiconifyKeyFocus { activate(managed, timestamp: timestamp) }
                } else {
                    restoreGeometry(managed)
                    raiseTransientFamily(managed)
                    if resources.raiseKeyFocus { activate(managed, timestamp: timestamp) }
                }
            }
        case .circleDown(let group):
            circleWindows(down: true, group: group)
        case .circleUp(let group):
            circleWindows(down: false, group: group)
        case .beep:
            XBell(display, 0)
        case .refresh:
            if resources.refreshByClearing {
                refreshWindowTree(root)
                refreshWorkspaceWindows()
            } else {
                refreshWorkspaceWindows()
            }
        case .refreshWindow:
            if let managed {
                XClearArea(display, managed.client, 0, 0, 0, 0, 1)
                draw(managed)
            }
        case .exec(let command):
            launch(command)
        case .focusKey:
            if let managed { activate(managed, timestamp: timestamp) }
        case .postWindowMenu:
            openMenu(
                named: managed?.clientResources.clientWindowMenu ?? resources.windowMenu,
                for: managed,
                at: nil
            )
        case .postRootMenu:
            openMenu(named: resources.rootMenu, for: nil, at: nil)
        case .menu(let name):
            openMenu(named: name, for: managed, at: nil)
        case .quit:
            closePopupMenu()
            if let onQuitRequested { onQuitRequested() }
            else { shouldQuit = true }
        case .exitSession:
            closePopupMenu()
            if !sendSessionManagerRequest(dtWmExitSession) {
                if let onQuitRequested { onQuitRequested() }
                else { shouldQuit = true }
            }
        case .lockDisplay:
            closePopupMenu()
            if !sendSessionManagerRequest(dtWmLockDisplay) {
                report("no CDE session manager is available to lock the display")
            }
        case .restart:
            closePopupMenu()
            if let onRestartRequested { onRestartRequested() }
            else { shouldQuit = true }
        case .nextColormap:
            if let target = managed ?? colormapFocusClient.flatMap({ windows[$0] }) {
                cycleColormap(for: target, backward: false)
            }
        case .previousColormap:
            if let target = managed ?? colormapFocusClient.flatMap({ windows[$0] }) {
                cycleColormap(for: target, backward: true)
            }
        case .focusColor:
            installActiveColormap()
        case .move:
            if let managed { beginInteractiveConfiguration(managed, resize: false) }
        case .resize:
            if let managed { beginInteractiveConfiguration(managed, resize: true) }
        case .nop:
            break
        case .separator, .title:
            report("configuration action is not yet executed: \(action)")
        case .unknown(let name, _):
            report("unsupported .mwmrc function \(name)")
        case .clientCommand(let id):
            invokeClientCommand(
                id,
                target: UInt64(truncatingIfNeeded: managed?.client ?? 0),
                timestamp: timestamp
            )
        case .packIcons:
            packIcons()
        case .passKeys:
            passKeyboardEventTo(timestamp: timestamp)
        case .screen(let name):
            warpToScreen(name)
        case .sendMessage(let number):
            if let managed {
                sendMotifMessage(number, to: managed.client)
            } else {
                report("f.send_msg requires a client context")
            }
        case .setBehavior:
            focusConfiguration.keyboard =
                focusConfiguration.keyboard == .explicit ? .pointer : .explicit
            report("keyboard focus policy switched to \(focusConfiguration.keyboard.rawValue)")
        case .invokeCommand(let name):
            guard let command = clientCommandRegistry.commands.values.first(where: {
                $0.name == name || $0.label == name
            }) else {
                report("f.invoke_command: unknown command \(name)")
                return
            }
            invokeClientCommand(
                command.id,
                target: UInt64(truncatingIfNeeded: managed?.client ?? 0),
                timestamp: timestamp
            )
        case .toggleFrontPanel:
            frontPanel?.toggleVisibility()
        case .desktopAction(let specification):
            guard let command = desktopActionController.command(
                forDesktopAction: specification
            ) else {
                report("f.action requires a CDE action name")
                return
            }
            launch(command)
        case .cci:
            break
        }
    }

    private func deleteWorkspace(at index: Int) {
        guard workspaces.contains(index), workspaces.count > 1 else { return }
        XGrabServer(display)
        defer {
            XUngrabServer(display)
            XFlush(display)
        }
        let deletedCurrentWorkspace = index == workspaces.current
        let followingWorkspace = index + 1 < workspaces.count ? index + 1 : 0
        let destinationBeforeRemoval = deletedCurrentWorkspace
            ? followingWorkspace
            : workspaces.current
        func remap(_ workspace: Int) -> Int {
            let survivingIndex = workspace == index ? destinationBeforeRemoval : workspace
            return survivingIndex > index ? survivingIndex - 1 : survivingIndex
        }
        let destination = remap(destinationBeforeRemoval)
        for managed in windows.values {
            if let workspace = managed.workspace {
                managed.workspace = remap(workspace)
            }
            if let occupied = managed.occupiedWorkspaces {
                var remapped = Set(occupied.filter { $0 != index }.map(remap))
                // CDE moves a window that lived only in the deleted
                // workspace to the default destination. Multi-workspace
                // windows simply lose the deleted membership.
                if remapped.isEmpty { remapped.insert(destination) }
                managed.occupiedWorkspaces = remapped
                if let workspace = managed.workspace, !remapped.contains(workspace) {
                    managed.workspace = remapped.contains(workspaces.current)
                        ? workspaces.current : remapped.min()
                }
            }
        }
        guard workspaces.delete(at: index) else { return }
        for box in iconBoxes.values { box.close() }
        iconBoxes.removeAll()
        workspaceForIconBox.removeAll()
        publishWorkspaceProperties()
        updateWorkarea()
        rebuildWorkspaceBridge()
        for managed in windows.values {
            publishWindowWorkspace(managed)
            updateVisibility(managed)
            if managed.minimized { showIcon(for: managed) }
        }
        installModalGrab()
        reconcileActiveWindow()
    }

    private func rebuildWorkspaceBridge() {
        cdeBridge = nil
        do {
            cdeBridge = try CdeWorkspaceBridge(display: display, root: root, workspaces: workspaces)
        } catch {
            report("cannot rebuild CDE workspace bridge: \(error)")
        }
    }

    private func showWorkspacePresence(for managed: ManagedWindow) {
        if workspacePresenceDialog == nil {
            workspacePresenceDialog = WorkspacePresenceDialog(display: display, root: root, visual: visual)
        }
        workspacePresenceTarget = managed.client
        let geometry = currentFrameRect(managed)
        workspacePresenceDialog?.show(
            title: managed.minimized ? "Icon: \(managed.title)" : "Window: \(managed.title)",
            workspaces: (0..<workspaces.count).compactMap { workspaces.name(for: $0) },
            current: workspaces.current,
            selected: managed.occupiedWorkspaces,
            x: geometry.x + 24,
            y: geometry.y + 32,
            screenWidth: Int(XDisplayWidth(display, screen)),
            screenHeight: Int(XDisplayHeight(display, screen))
        )
    }

    private func handleWorkspacePresenceButtonPress(_ event: XButtonEvent) -> Bool {
        guard workspacePresenceDialog?.windowID == event.window,
              let dialog = workspacePresenceDialog else { return false }
        switch dialog.handleButton(button: event.button, x: Int(event.x), y: Int(event.y)) {
        case .pending:
            break
        case .cancel:
            closeWorkspacePresence()
        case .apply(let selection):
            if let client = workspacePresenceTarget, let managed = windows[client] {
                for member in transientTree(of: transientLeader(of: managed)) {
                    for box in iconBoxes.values { box.remove(client: member.client) }
                }
                applyWorkspacePresence(selection, to: managed)
            }
            closeWorkspacePresence()
        }
        return true
    }

    private func closeWorkspacePresence() {
        workspacePresenceDialog?.close()
        workspacePresenceDialog = nil
        workspacePresenceTarget = nil
    }

    private func showInstantTitleDialog(for managed: ManagedWindow) {
        if instantTitleDialog == nil {
            instantTitleDialog = InstantTitleDialog(display: display, root: root, visual: visual)
        }
        instantTitleTarget = managed.client
        let geometry = currentFrameRect(managed)
        instantTitleDialog?.show(
            value: managed.title,
            x: geometry.x + 32,
            y: geometry.y + 44,
            screenWidth: Int(XDisplayWidth(display, screen)),
            screenHeight: Int(XDisplayHeight(display, screen))
        )
    }

    private func handleInstantTitleKeyPress(_ event: XKeyEvent) -> Bool {
        guard instantTitleDialog?.windowID == event.window,
              let dialog = instantTitleDialog else { return false }
        applyInstantTitleResult(dialog.handleKey(event))
        return true
    }

    private func handleInstantTitleButtonPress(_ event: XButtonEvent) -> Bool {
        guard instantTitleDialog?.windowID == event.window,
              let dialog = instantTitleDialog else { return false }
        applyInstantTitleResult(dialog.handleButton(x: Int(event.x), y: Int(event.y)))
        return true
    }

    private func handleVersionButtonPress(_ event: XButtonEvent) -> Bool {
        guard versionDialog?.window == event.window else { return false }
        _ = versionDialog?.handleButton(x: Int(event.x), y: Int(event.y))
        if versionDialog?.window == 0 { versionDialog = nil }
        return true
    }

    private func applyInstantTitleResult(_ result: InstantTitleDialog.Result) {
        switch result {
        case .pending:
            break
        case .cancel:
            closeInstantTitleDialog()
        case .save(let title):
            if let client = instantTitleTarget, let managed = windows[client] {
                if title.isEmpty {
                    XDeleteProperty(display, client, netWmVisibleName)
                    XDeleteProperty(display, client, netWmVisibleIconName)
                    managed.title = readTitle(client)
                } else {
                    writeUtf8(title, to: client, property: netWmVisibleName)
                    writeUtf8(title, to: client, property: netWmVisibleIconName)
                    managed.title = title
                }
                managed.icon?.update(title: managed.title)
                for box in iconBoxes.values { box.remove(client: client) }
                if managed.minimized { showIcon(for: managed) }
                draw(managed)
            }
            closeInstantTitleDialog()
        }
    }

    private func closeInstantTitleDialog() {
        instantTitleDialog?.close()
        instantTitleDialog = nil
        instantTitleTarget = nil
    }

    private func cycleFocus(
        backward: Bool,
        timestamp: Time,
        group: MwmWindowGroup = .default
    ) {
        if windows.values.contains(where: {
            $0.policy.inputMode == .systemModal && !$0.minimized && isVisible($0)
        }) {
            return
        }
        let candidates = windowOrder.compactMap { windows[$0] }.filter { candidate in
            let hasTransientFlag = candidate.transientFor != nil || windows.values.contains {
                $0.transientFor == candidate.client
            }
            let isInRequestedGroup = (group.contains(.window) && !candidate.minimized)
                || (group.contains(.icon) && candidate.minimized)
                || (group.contains(.transient) && hasTransientFlag)
            return isVisible(candidate)
                && canReceiveFocus(candidate)
                && isInRequestedGroup
        }
        guard !candidates.isEmpty else { return }
        let current = candidates.firstIndex { $0.client == activeClient }
        let next: Int
        if let current {
            next = (current + (backward ? candidates.count - 1 : 1)) % candidates.count
        } else {
            next = backward ? candidates.count - 1 : 0
        }
        activate(candidates[next], timestamp: timestamp)
    }

    private func circleWindows(down: Bool, group: MwmWindowGroup) {
        var stack: [(managed: ManagedWindow, window: Window, geometry: FrameRect, isFrame: Bool)] = []
        for candidate in windowOrder.compactMap({ windows[$0] }) {
            guard isVisible(candidate) else { continue }
            let hasTransient = candidate.transientFor != nil || windows.values.contains {
                $0.transientFor == candidate.client
            }
            let target: Window
            let isFrame: Bool
            if candidate.minimized {
                guard group.contains(.icon), let icon = candidate.icon else { continue }
                target = icon.window
                isFrame = false
            } else {
                guard group.contains(.window) || (group.contains(.transient) && hasTransient) else { continue }
                target = candidate.frame
                isFrame = true
            }
            var geometry = FrameRect(x: 0, y: 0, width: 0, height: 0)
            var geometryRoot: Window = 0
            var x: Int32 = 0
            var y: Int32 = 0
            var width: UInt32 = 0
            var height: UInt32 = 0
            var border: UInt32 = 0
            var depth: UInt32 = 0
            guard XGetGeometry(display, target, &geometryRoot, &x, &y, &width, &height, &border, &depth) != 0 else {
                continue
            }
            var rootX: Int32 = 0
            var rootY: Int32 = 0
            var child: Window = 0
            _ = XTranslateCoordinates(display, target, root, 0, 0, &rootX, &rootY, &child)
            geometry = FrameRect(x: Int(rootX), y: Int(rootY), width: Int(width), height: Int(height))
            stack.append((candidate, target, geometry, isFrame))
        }
        guard stack.count > 1 else { return }
        func overlaps(_ lhs: FrameRect, _ rhs: FrameRect) -> Bool {
            let a = lhs
            let b = rhs
            return a.x < b.x + b.width && b.x < a.x + a.width
                && a.y < b.y + b.height && b.y < a.y + a.height
        }
        if down {
            for index in stack.indices.reversed() {
                let candidate = stack[index]
                if stack[..<index].contains(where: { overlaps(candidate.geometry, $0.geometry) }) {
                    if candidate.isFrame { lowerTransientFamily(candidate.managed) }
                    else { XLowerWindow(display, candidate.window); publishClientStackingList() }
                    return
                }
            }
        } else {
            for index in stack.indices {
                let candidate = stack[index]
                if stack.dropFirst(index + 1).contains(where: { overlaps(candidate.geometry, $0.geometry) }) {
                    if candidate.isFrame { raiseTransientFamily(candidate.managed) }
                    else { XRaiseWindow(display, candidate.window); publishClientStackingList() }
                    return
                }
            }
        }
    }

    private func handleFocusOut(_ event: XFocusChangeEvent) {
        guard resources.enforceKeyFocus,
              focusConfiguration.keyboard == .explicit,
              let activeClient,
              let managed = windows[activeClient],
              event.window == managed.client,
              event.mode == 0,
              event.detail != 2 else { return }
        var focusedWindow: Window = 0
        var revertTo: Int32 = 0
        XGetInputFocus(display, &focusedWindow, &revertTo)
        let focusedClient = windows[focusedWindow]?.client ?? clientForFrame[focusedWindow]
        if let focusedClient, let focused = windows[focusedClient], canReceiveFocus(focused) {
            adoptFocus(focused)
            return
        }
        if clientAcceptsInput(managed.client) {
            XSetInputFocus(display, managed.client, 1, lastUserTime)
        } else if supportsProtocol(wmTakeFocus, client: managed.client) {
            sendProtocol(wmTakeFocus, to: managed.client, timestamp: lastUserTime)
        }
    }

    private func handleFocusIn(_ event: XFocusChangeEvent) {
        guard event.mode == 0, event.detail != 2,
              let client = windows[event.window]?.client ?? clientForFrame[event.window],
              let managed = windows[client], canReceiveFocus(managed) else { return }
        let permitted = focusTarget(allowing: managed)
        if permitted !== managed {
            activateModal(permitted, timestamp: lastUserTime)
            return
        }
        adoptFocus(managed)
    }

    private func adoptFocus(_ managed: ManagedWindow) {
        guard activeClient != managed.client else { return }
        if let activeClient, let previous = windows[activeClient], previous !== managed {
            previous.active = false
            draw(previous)
        }
        activeClient = managed.client
        managed.active = true
        focusPriority &+= 1
        managed.focusPriority = focusPriority
        managed.icon?.hide()
        if focusConfiguration.colormap == .keyboard { installActiveColormap() }
        draw(managed)
        writeWindowList([managed.client], property: netActiveWindow)
        frontPanel?.update(
            workspaces: (0..<workspaces.count).compactMap { workspaces.name(for: $0) },
            current: workspaces.current,
            windows: frontPanelTasks()
        )
    }

    private func handlePointerEnter(_ event: XCrossingEvent) {
        guard event.mode == 0,
              let client = windows[event.window] != nil ? event.window : clientForFrame[event.window],
              let managed = windows[client] else { return }
        if focusConfiguration.colormap == .pointer {
            pointerColormapClient = managed.client
            installActiveColormap()
        }
        guard focusConfiguration.keyboard == .pointer else { return }
        pendingPointerFocus = (managed.client,
                               Date().addingTimeInterval(Double(focusConfiguration.autoRaiseDelayMilliseconds) / 1_000))
        if focusConfiguration.autoRaiseDelayMilliseconds == 0 {
            pendingPointerFocus = nil
            let autoRaise = focusConfiguration.autoRaise
                || managed.clientResources.clientFocusAutoRaise
            activate(managed, raise: autoRaise)
        } else {
            // X11EventLoop shortens its poll timeout to this deadline and
            // fires the focus transition on the X-owning thread.
        }
    }

    private func firePendingPointerFocusIfDue() {
        guard let pending = pendingPointerFocus, Date() >= pending.deadline else { return }
        pendingPointerFocus = nil
        guard !shouldQuit, !isShuttingDown, focusConfiguration.keyboard == .pointer,
              let managed = windows[pending.client], managed.lifecycle == .managed,
              !managed.minimized, isVisible(managed) else { return }
        let autoRaise = focusConfiguration.autoRaise || managed.clientResources.clientFocusAutoRaise
        activate(managed, raise: autoRaise)
    }

    private func handlePointerLeave(_ event: XCrossingEvent) {
        guard event.mode == 0 else { return }
        if focusConfiguration.colormap == .pointer, event.detail != 2,
           pointerColormapClient == (clientForFrame[event.window] ?? event.window) {
            pointerColormapClient = nil
            installActiveColormap()
        }
        pendingPointerFocus = nil
    }

    private func installConfiguredKeyBindings() {
        let ignoredModifiers: [UInt32] = [0, 1 << 1, 1 << 4, (1 << 1) | (1 << 4)]
        var bindings = Set(configuration.keyBindings)
        for menuName in configuration.menus.keys {
            bindings.formUnion(configuration.selecting(
                keyBindings: resources.keyBindings,
                buttonBindings: resources.buttonBindings,
                windowMenu: menuName
            ).keyBindings)
        }
        for binding in bindings {
            let keycode = XKeysymToKeycode(display, XStringToKeysym(binding.key))
            if keycode == 0 {
                report("cannot bind \(binding.key): key is absent from the X11 keyboard map")
                continue
            }
            for ignored in ignoredModifiers {
                XGrabKey(
                    display,
                    Int32(keycode),
                    binding.modifiers | ignored,
                    root,
                    0,
                    1,
                    1
                )
            }
        }
    }

    private func installConfiguredButtonBindings() {
        let ignoredModifiers: [UInt32] = [0, 1 << 1, 1 << 4, (1 << 1) | (1 << 4)]
        for binding in configuration.buttonBindings where binding.contexts.contains(.root) {
            let needsRelease = configuration.buttonBindings.contains {
                $0.contexts.contains(.root) && $0.button == binding.button
                    && $0.modifiers == binding.modifiers && $0.kind != .press
            }
            let eventMask = UInt32(
                XEventMask.buttonPress | (needsRelease ? XEventMask.buttonRelease : 0)
            )
            for ignored in ignoredModifiers {
                XGrabButton(
                    display,
                    UInt32(binding.button),
                    binding.modifiers | ignored,
                    root,
                    0,
                    eventMask,
                    1,
                    1,
                    0,
                    0
                )
            }

        }
    }

    private func loadFocusConfiguration() {
        focusConfiguration.keyboard = resources.keyboardFocusPolicy == .pointer ? .pointer : .explicit
        focusConfiguration.colormap = resources.colormapFocusPolicy == .pointer ? .pointer : .keyboard
        focusConfiguration.autoRaise = resources.focusAutoRaise
        focusConfiguration.autoRaiseDelayMilliseconds = resources.autoRaiseDelay
        focusConfiguration.focusOnMap = resources.startupKeyFocus
    }

    private func configuredButtonBinding(
        for event: XButtonEvent,
        context: MwmContext,
        kind: MwmButtonEvent = .press
    ) -> MwmButtonBinding? {
        let modifiers = normalizedButtonModifiers(event.state)
        return configuration.buttonBindings.first {
            $0.button == Int(event.button)
                && $0.modifiers == modifiers
                && $0.kind == kind
                && $0.contexts.contains(context)
        }
    }

    private func normalizedButtonModifiers(_ state: UInt32) -> UInt32 {
        let ignored = UInt32(
            (1 << 1) | (1 << 4) | (1 << 8) | (1 << 9) | (1 << 10) | (1 << 11) | (1 << 12)
        )
        return state & ~ignored
    }

    private func beginConfiguredButtonAction(
        _ event: XButtonEvent,
        context: MwmContext,
        managed: ManagedWindow?
    ) -> Bool {
        let configuredKinds: [MwmButtonEvent] = [.release, .click, .doubleClick]
        guard configuredKinds.contains(where: {
            configuredButtonBinding(for: event, context: context, kind: $0) != nil
        }) else { return false }
        if let binding = configuredButtonBinding(for: event, context: context, kind: .doubleClick),
           let previous = lastButtonClick,
           previous.button == Int(event.button),
           previous.modifiers == normalizedButtonModifiers(event.state),
           previous.window == event.window,
           previous.context == context,
           previous.client == managed?.client,
           UInt32(truncatingIfNeeded: event.time) &- UInt32(truncatingIfNeeded: previous.time)
               <= UInt32(clamping: resources.doubleClickTime) {
            lastButtonClick = nil
            execute(binding.action, for: managed, timestamp: event.time)
            return true
        }
        let requiresUngrab = event.window != root
            && windows[event.window] == nil
            && (clientForFrame[event.window] != nil
                || clientForIcon[event.window] != nil
                || workspaceForIconBox[event.window] != nil)
        if requiresUngrab,
           XGrabPointer(
               display,
               event.window,
               0,
               UInt32(XEventMask.buttonRelease),
               1,
               1,
               0,
               0,
               event.time
           ) != 0 {
            report("cannot track configured button release for window \(event.window)")
            return false
        }
        pendingButtonAction = PendingButtonAction(
            button: Int(event.button),
            modifiers: normalizedButtonModifiers(event.state),
            window: event.window,
            context: context,
            client: managed?.client,
            requiresUngrab: requiresUngrab,
            rootX: Int(event.x_root),
            rootY: Int(event.y_root)
        )
        return true
    }

    private func buttonContext(
        for event: XButtonEvent
    ) -> (context: MwmContext, managed: ManagedWindow?)? {
        if event.window == root { return (.root, nil) }
        if let managed = windows[event.window] { return (.client, managed) }
        if let client = clientForFrame[event.window], let managed = windows[client] {
            return (frameContext(for: event, managed: managed), managed)
        }
        if let client = clientForIcon[event.window], let managed = windows[client] {
            return (.icon, managed)
        }
        if let workspace = workspaceForIconBox[event.window],
           let box = iconBoxes[workspace],
           let client = box.client(at: Int(event.y), x: Int(event.x)),
           let managed = windows[client] {
            return (.icon, managed)
        }
        return nil
    }

    private func openMenu(named name: String, for managed: ManagedWindow?, at point: (x: Int, y: Int)?) {
        guard managed?.policy.canShowMenu ?? true else { return }
        guard let spec = clientCommandMenus[name] ?? configuration.menus[name] else {
            report("unknown menu \(name)")
            return
        }
        closePopupMenu()
        let menuSpec = configuration.menus[name] == nil
            ? spec
            : expandClientCommands(in: spec, for: managed)
        let menu = PopupMenu(display: display, root: root, visual: visual, menu: menuSpec)
        popupMenu = menu
        popupTarget = managed
        let position = point ?? menuPosition(for: managed)
        if !menu.show(at: position.x, y: position.y) {
            report("cannot grab keyboard for menu \(name)")
        }
    }

    private func expandClientCommands(in menu: MwmMenu, for managed: ManagedWindow?) -> MwmMenu {
        clientCommandMenus.removeAll()
        let client = managed.map { UInt32(truncatingIfNeeded: $0.client) }
        let commands = (managed.map {
            clientCommandRegistry.menuItems(for: UInt32(truncatingIfNeeded: $0.client))
        } ?? clientCommandRegistry.rootMenuItems()).filter { $0.isEnabled(for: client) }
        let templates = menu.items.enumerated().compactMap { index, item -> (Int, MwmMenuItem, String, [String])? in
            guard case .cci(let modifier, let entries) = item.action else { return nil }
            return (index, item, modifier, entries.map {
                String($0.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
            })
        }
        func menuItem(
            for command: ClientCommand,
            template: MwmMenuItem?,
            cascade: Bool = false,
            ancestors: Set<UInt32> = []
        ) -> MwmMenuItem {
            let label = template.flatMap { $0.label == "DEFAULT_NAME" ? nil : $0.label }
                ?? command.label
            let children = commands.filter { $0.parent == command.id && !ancestors.contains($0.id) }
            var action = MwmAction.clientCommand(command.id)
            if cascade, !children.isEmpty {
                let submenuName = "__mwm_cci_\(command.id)"
                let visited = ancestors.union([command.id])
                let childrenItems = children.map {
                    menuItem(for: $0, template: nil, cascade: true, ancestors: visited)
                }
                clientCommandMenus[submenuName] = MwmMenu(name: submenuName, items: childrenItems)
                action = .menu(submenuName)
            }
            return MwmMenuItem(
                label: label,
                mnemonic: template?.mnemonic,
                accelerator: template?.accelerator,
                action: action
            )
        }
        guard !templates.isEmpty else {
            return MwmMenu(name: menu.name, items: menu.items + commands.map { menuItem(for: $0, template: nil) })
        }

        var matches: [Int: [MwmMenuItem]] = [:]
        for command in commands {
            guard let path = clientCommandPath(command) else { continue }
            let candidates = templates.filter { clientCommandPattern($0.3, matches: path) }
            let best = candidates.sorted { left, right in
                let leftWildcards = left.3.filter { $0 == "*" }.count
                let rightWildcards = right.3.filter { $0 == "*" }.count
                if leftWildcards != rightWildcards { return leftWildcards < rightWildcards }
                for (a, b) in zip(left.3, right.3) where (a == "*") != (b == "*") {
                    return a != "*"
                }
                return left.0 < right.0
            }.first
            guard let best, best.2 != "exclude" else { continue }
            let cascade = best.2 == "cascade" || best.2 == "delimit_cascade"
            matches[best.0, default: []].append(menuItem(for: command, template: best.1, cascade: cascade))
        }
        var items: [MwmMenuItem] = []
        for (index, item) in menu.items.enumerated() {
            guard case .cci(let modifier, _) = item.action else {
                items.append(item)
                continue
            }
            guard let expanded = matches[index], !expanded.isEmpty else { continue }
            let delimit = modifier == "delimit" || modifier == "delimit_inline" || modifier == "delimit_cascade"
            if delimit { items.append(MwmMenuItem(label: "", mnemonic: nil, accelerator: nil, action: .separator)) }
            items.append(contentsOf: expanded)
            if delimit { items.append(MwmMenuItem(label: "", mnemonic: nil, accelerator: nil, action: .separator)) }
        }
        return MwmMenu(name: menu.name, items: items)
    }

    private func clientCommandPath(_ command: ClientCommand) -> [String]? {
        var path = [command.name]
        var parent = command.parent
        var visited: Set<UInt32> = [command.id]
        while parent != 0 {
            guard visited.insert(parent).inserted,
                  let ancestor = clientCommandRegistry.command(parent) else {
                report("invalid client command hierarchy for \(command.name)")
                return nil
            }
            path.append(ancestor.name)
            parent = ancestor.parent
        }
        return Array(path.reversed())
    }

    private func clientCommandPattern(_ pattern: [String], matches path: [String]) -> Bool {
        func match(_ patternIndex: Int, _ pathIndex: Int) -> Bool {
            if patternIndex == pattern.count { return pathIndex == path.count }
            guard pathIndex < path.count else { return false }
            if pattern[patternIndex] == "*" {
                return (pathIndex..<path.count).contains { match(patternIndex + 1, $0 + 1) }
            }
            return pattern[patternIndex] == path[pathIndex] && match(patternIndex + 1, pathIndex + 1)
        }
        return match(0, 0)
    }

    private func menuPosition(for managed: ManagedWindow?) -> (x: Int, y: Int) {
        if let managed {
            let rect = currentFrameRect(managed)
            return (rect.x + managed.policy.metrics.border, rect.y + managed.policy.metrics.titleHeight)
        }
        var rootWindow: Window = 0
        var child: Window = 0
        var rootX: Int32 = 0
        var rootY: Int32 = 0
        var childX: Int32 = 0
        var childY: Int32 = 0
        var mask: UInt32 = 0
        _ = XQueryPointer(display, root, &rootWindow, &child, &rootX, &rootY, &childX, &childY, &mask)
        return (Int(rootX), Int(rootY))
    }

    private func handlePopupButtonPress(_ event: XButtonEvent) -> Bool {
        guard let popupMenu, event.window == popupMenu.window else { return false }
        let item = popupMenu.item(at: Int(event.y))
        if let item {
            performPopupItem(item, timestamp: event.time)
        }
        return true
    }

    private func performPopupItem(_ item: MwmMenuItem, timestamp: Time) {
        switch item.action {
        case .separator, .title:
            return
        default:
            let target = popupTarget
            closePopupMenu()
            execute(item.action, for: target, timestamp: timestamp)
        }
    }

    private func closePopupMenu() {
        popupMenu?.close()
        popupMenu = nil
        popupTarget = nil
    }

    private func commandAtom(_ atom: Atom) -> Atom? {
        [
            motifWmDefineCommand,
            motifWmIncludeCommand,
            motifWmRemoveCommand,
            motifWmEnableCommand,
            motifWmDisableCommand,
            motifWmRenameCommand,
            motifWmInvokeCommand,
            motifWmRequestCommand,
        ].contains(atom) ? atom : nil
    }

    private func processClientCommandMessage(_ event: XClientMessageEvent) {
        let id = UInt32(truncatingIfNeeded: event.data.l.0)
        switch event.message_type {
        case motifWmRemoveCommand:
            clientCommandRegistry.remove(id)
        case motifWmEnableCommand:
            clientCommandRegistry.setEnabled(
                true,
                id: id,
                for: UInt32(truncatingIfNeeded: event.data.l.1)
            )
        case motifWmDisableCommand:
            clientCommandRegistry.setEnabled(
                false,
                id: id,
                for: UInt32(truncatingIfNeeded: event.data.l.1)
            )
        case motifWmIncludeCommand:
            clientCommandRegistry.include(id, client: UInt32(truncatingIfNeeded: event.data.l.1))
        case motifWmInvokeCommand:
            invokeClientCommand(
                id,
                target: UInt64(truncatingIfNeeded: event.data.l.1),
                timestamp: lastUserTime
            )
        case motifWmRenameCommand:
            if let label = readStringProperty(event.message_type, from: event.window) {
                clientCommandRegistry.rename(id, to: label)
            }
        case motifWmRequestCommand:
            publishClientCommandRegistry(to: Window(truncatingIfNeeded: event.data.l.1))
        case motifWmDefineCommand:
            processClientCommandProperty(event.message_type, source: event.window)
        default:
            report("unknown client command message \(event.message_type)")
        }
    }

    private func processClientCommandProperty(_ atom: Atom, source: Window = 0) {
        let owner = source == 0 ? root : source
        guard let definition = readStringProperty(atom, from: owner),
              let parsed = parseClientCommandDefinition(definition, source: owner) else {
            report("invalid client command definition property \(atom)")
            return
        }
        clientCommandRegistry.define(
            id: parsed.id,
            selectionOwner: parsed.selectionOwner,
            parent: parsed.parent,
            name: parsed.name,
            label: parsed.label,
            notifyWindow: parsed.notifyWindow
        )
    }

    private func parseClientCommandDefinition(
        _ definition: String,
        source: Window
    ) -> (
        id: UInt32,
        selectionOwner: UInt32,
        parent: UInt32,
        name: String,
        label: String,
        notifyWindow: UInt32
    )? {
        let fields = definition.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard fields.count >= 5,
              let id = UInt32(fields[0]),
              let selectionOwner = UInt32(fields[1]),
              let parent = UInt32(fields[2]) else { return nil }
        let notifyWindow = fields.count >= 6 ? UInt32(fields[5]) ?? UInt32(source) : UInt32(source)
        return (id, selectionOwner, parent, fields[3], fields[4], notifyWindow)
    }

    private func invokeClientCommand(_ id: UInt32, target: UInt64, timestamp: Time) {
        guard let command = clientCommandRegistry.command(id),
              command.isEnabled(for: UInt32(truncatingIfNeeded: target)) else {
            report("cannot invoke disabled or unknown client command \(id)")
            return
        }
        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.display = display
        event.xclient.window = Window(command.notifyWindow)
        event.xclient.message_type = motifWmInvokeCommand
        event.xclient.format = 32
        event.xclient.data.l = (
            Int(command.id),
            Int(target),
            Int(truncatingIfNeeded: timestamp),
            0,
            0
        )
        XSendEvent(display, Window(command.notifyWindow), 0, 0, &event)
    }

    private func publishClientCommandRegistry(to requester: Window) {
        guard requester != 0 else { return }
        let entries = clientCommandRegistry.commands.values.sorted { $0.id < $1.id }.map {
            "\($0.id)|\($0.selectionOwner)|\($0.parent)|\($0.name)|\($0.label)|\($0.enabled ? 1 : 0)"
        }
        let bytes = Array(entries.joined(separator: "\n").utf8)
        bytes.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display,
                requester,
                motifWmRequestCommand,
                utf8String,
                8,
                0,
                buffer.baseAddress,
                Int32(buffer.count)
            )
        }
    }

    private func packIcons() {
        let width = Int(XDisplayWidth(display, screen))
        let height = Int(XDisplayHeight(display, screen))
        if resources.iconAutoPlace {
            let grid = IconPlacementGrid(
                resource: resources.iconPlacement,
                width: width,
                height: height,
                margin: resources.iconPlacementMargin
            )
            let icons = windows.values.filter { $0.minimized && $0.icon != nil }.sorted {
                let left = iconPlaces[$0.client] ?? Int.max
                let right = iconPlaces[$1.client] ?? Int.max
                return left == right ? $0.client < $1.client : left < right
            }
            for (place, managed) in icons.prefix(grid.totalPlaces).enumerated() {
                let position = grid.position(for: place)
                iconPlaces[managed.client] = place
                if let icon = managed.icon {
                    XMoveWindow(display, icon.window, Int32(position.x), Int32(position.y))
                }
            }
        }
        for box in iconBoxes.values {
            box.render()
            XRaiseWindow(display, box.window)
        }
    }

    private func passKeyboardEventTo(timestamp: Time) {
        XAllowEvents(display, 3, timestamp == 0 ? lastUserTime : timestamp)
    }

    private func warpToScreen(_ name: String) {
        let target: Int32?
        if let numeric = Int32(name) {
            target = numeric
        } else {
            target = resources.screenNames.first(where: { $0.value == name })
                .map { Int32($0.key) }
        }
        guard let target, target >= 0, target < XScreenCount(display) else {
            report("unknown screen \(name)")
            return
        }
        let targetRoot = XRootWindow(display, target)
        XWarpPointer(
            display,
            0,
            targetRoot,
            0,
            0,
            0,
            0,
            Int32(XDisplayWidth(display, target) / 2),
            Int32(XDisplayHeight(display, target) / 2)
        )
    }

    private func sendMotifMessage(_ number: UInt32, to client: Window) {
        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.display = display
        event.xclient.window = client
        event.xclient.message_type = XInternAtom(display, "_MOTIF_WM_MESSAGES", 0)
        event.xclient.format = 32
        event.xclient.data.l = (Int(number), 0, 0, 0, 0)
        XSendEvent(display, client, 0, 0, &event)
    }

    private func handleSelectionRequest(_ incoming: XSelectionRequestEvent) {
        var request = incoming
        if request.property == 0 { request.property = request.target }
        guard selectionOwners.contains(request.selection) else { return }
        if wsmTransport.handle(
            request,
            formats: WSMProtocol.ConfigFormats(),
            additionalTargets: [
                motifWmDefineCommand, motifWmIncludeCommand,
                motifWmRemoveCommand, motifWmEnableCommand,
                motifWmDisableCommand, motifWmRenameCommand,
                motifWmInvokeCommand, motifWmRequestCommand,
            ],
            dispatch: { [weak self] in
                guard let self else { return nil }
                return self.onWsmRequest?($0) ?? self.handleWsmRequest($0)
            },
            convertAdditional: { [weak self] in self?.processSelectionCommand($0) ?? false }
        ) {
            return
        }
        var property = request.property
        let converted: Bool
        switch request.target {
        case targets:
            converted = writeSelectionAtoms(clientCommandSelectionTargets,
                                            request: request, propertyType: Atom(4))
        case timestampAtom:
            converted = writeSelectionLongs([Int(request.time)], request: request)
        case multiple:
            converted = convertMultipleSelection(request)
        case motifWmDefineCommand, motifWmIncludeCommand, motifWmRemoveCommand,
             motifWmEnableCommand, motifWmDisableCommand, motifWmRenameCommand,
             motifWmRequestCommand:
            converted = processSelectionCommand(request)
        default:
            converted = false
        }
        if !converted { property = 0 }
        var notification = XEvent()
        notification.xselection.type = 31
        notification.xselection.display = display
        notification.xselection.requestor = request.requestor
        notification.xselection.selection = request.selection
        notification.xselection.target = request.target
        notification.xselection.property = property
        notification.xselection.time = request.time
        XSendEvent(display, request.requestor, 0, 0, &notification)
    }

    private var wsmConfigFormats: WSMProtocol.ConfigFormats {
        let scalar = { (name: String) in WSMProtocol.Attribute(name: name, size: 32, isList: false) }
        return WSMProtocol.ConfigFormats(
            acceptsDiffs: true,
            global: [scalar("currentWorkspace"), scalar("workspaceCount")],
            window: [scalar("workspace")],
            icon: [scalar("workspace")]
        )
    }

    /// Implements the WM side of the WSM selection protocol.  Values are
    /// deliberately limited to state the Swift WM owns; unsupported/invalid
    /// operations fail conversion instead of returning fabricated data.
    private func handleWsmRequest(_ request: WSMProtocol.Request) -> WSMProtocol.Reply? {
        switch request {
        case .connect(let versions):
            return versions.contains(1) ? .connect(version: 1) : nil
        case .extensions:
            return .extensions([])
        case .configFormat:
            return .configFormat(wsmConfigFormats)
        case .getState(let window, _):
            if window == 0 {
                return .getState([.init(window: 0, data: [
                    .init(name: "currentWorkspace", value: .scalar(UInt32(workspaces.current))),
                    .init(name: "workspaceCount", value: .scalar(UInt32(workspaces.count))),
                ])])
            }
            guard let (managed, _) = wsmManagedWindow(window) else {
                return .getState([])
            }
            return .getState([wsmWindowInfo(managed, encodedWindow: window)])
        case .setState(let windowsToUpdate):
            for info in windowsToUpdate {
                for item in info.data {
                    guard case .scalar(let rawValue) = item.value else { return nil }
                    switch item.name.lowercased() {
                    case "currentworkspace" where info.window == 0:
                        let index = Int(rawValue)
                        guard workspaces.contains(index) else { return nil }
                        selectWorkspace(index)
                    case "workspace":
                        guard let (managed, _) = wsmManagedWindow(info.window) else { return nil }
                        if rawValue == UInt32.max {
                            managed.workspace = nil
                            managed.occupiedWorkspaces = nil
                        } else {
                            let index = Int(rawValue)
                            guard workspaces.contains(index) else { return nil }
                            managed.workspace = index
                            managed.occupiedWorkspaces = [index]
                        }
                        managed.hasExplicitWorkspace = true
                        publishWindowWorkspace(managed)
                        updateVisibility(managed)
                        reconcileActiveWindow()
                    default:
                        return nil
                    }
                }
            }
            return .setState
        case .registerWindow(let window):
            guard let (managed, _) = wsmManagedWindow(window) else { return nil }
            return .registerWindow(wsmWindowInfo(managed).data)
        case .getBackgroundWindow(let requestedScreen):
            guard Int32(requestedScreen) == screen else { return nil }
            let candidate = wsmBackgroundWindow != 0
                ? wsmBackgroundWindow
                : (desktopWindows.sorted().first ?? root)
            return .getBackgroundWindow(UInt32(truncatingIfNeeded: candidate))
        case .setBackgroundWindow(let rawWindow):
            let window = Window(truncatingIfNeeded: rawWindow & WSMProtocol.windowMask)
            guard window == root || isDesktopWindow(window) else { return nil }
            if window != root { registerDesktopWindow(window) }
            wsmBackgroundWindow = window
            XMapWindow(display, window)
            XLowerWindow(display, window)
            return .setBackgroundWindow(UInt32(truncatingIfNeeded: window))
        case .windows(let locationFlags, let properties, let matches):
            publishClientStackingList()
            return .windows(wsmWindowEntries(
                locationFlags: locationFlags,
                properties: properties,
                matches: matches
            ))
        case .focus:
            return .focus(UInt32(truncatingIfNeeded: activeClient ?? 0))
        case .pointer:
            var rootWindow: Window = 0
            var child: Window = 0
            var rootX: Int32 = 0
            var rootY: Int32 = 0
            var childX: Int32 = 0
            var childY: Int32 = 0
            var mask: UInt32 = 0
            guard XQueryPointer(
                display, root, &rootWindow, &child, &rootX, &rootY,
                &childX, &childY, &mask
            ) != 0 else { return .pointer(window: 0, locationFlags: 0) }
            guard let (managed, location) = wsmManagedWindow(UInt32(truncatingIfNeeded: child)) else {
                return .pointer(window: UInt32(truncatingIfNeeded: child), locationFlags: 0)
            }
            return .pointer(window: UInt32(truncatingIfNeeded: managed.client), locationFlags: location)
        }
    }

    private func wsmWindowInfo(
        _ managed: ManagedWindow,
        encodedWindow: UInt32? = nil
    ) -> WSMProtocol.WindowInfo {
        WSMProtocol.WindowInfo(
            window: encodedWindow ?? UInt32(truncatingIfNeeded: managed.client),
            data: [.init(
                name: "workspace",
                value: .scalar(UInt32(truncatingIfNeeded: managed.workspace ?? Int(UInt32.max)))
            )]
        )
    }

    /// Resolves an XID through client, frame and icon ancestry, matching the
    /// lookup performed by C `GetPCD` after stripping the WSM special-ID bits.
    private func wsmManagedWindow(_ rawWindow: UInt32) -> (ManagedWindow, UInt32)? {
        let window = Window(truncatingIfNeeded: rawWindow & WSMProtocol.windowMask)
        if let managed = windows[window] { return (managed, 0) }
        if let client = clientForFrame[window], let managed = windows[client] { return (managed, 1) }
        if let client = clientForIcon[window], let managed = windows[client] { return (managed, 2) }

        var current = window
        var visited: Set<Window> = []
        while current != 0, visited.insert(current).inserted {
            var treeRoot: Window = 0
            var parent: Window = 0
            var children: UnsafeMutablePointer<Window>?
            var count: UInt32 = 0
            guard XQueryTree(display, current, &treeRoot, &parent, &children, &count) != 0 else { break }
            if let children { XFree(children) }
            if let managed = windows[parent] { return (managed, 0) }
            if let client = clientForFrame[parent], let managed = windows[client] { return (managed, 1) }
            if let client = clientForIcon[parent], let managed = windows[client] { return (managed, 2) }
            if parent == treeRoot || parent == current { break }
            current = parent
        }
        return nil
    }

    private func wsmWindowEntries(
        locationFlags: UInt32,
        properties: [UInt32],
        matches: [WSMProtocol.AttributePair]
    ) -> [WSMProtocol.WindowEntry] {
        let requestedLocations: [(UInt32, (ManagedWindow) -> (Window, Bool))] = [
            (0, { ($0.client, false) }),
            (1, { ($0.frame, false) }),
            (2, { ($0.icon?.window ?? 0, true) }),
        ].filter { locationFlags & (1 << $0.0) != 0 }
        return windowOrder.compactMap { client in
            guard let managed = windows[client] else { return nil }
            let locatedWindows = requestedLocations.map { $0.1(managed) }.filter { $0.0 != 0 }
            guard !locatedWindows.isEmpty else { return nil }
            var matchingProperties: [UInt32] = []
            for (index, property) in properties.enumerated() {
                let pair = matches.indices.contains(index) ? matches[index] : .init(allowed: [], prohibited: [])
                let matched = locatedWindows.contains { entry in
                    guard let values = wsmPropertyValues(window: entry.0, property: Atom(property)) else {
                        return false
                    }
                    return pair.allowed.allSatisfy(values.contains)
                        && pair.prohibited.allSatisfy { !values.contains($0) }
                }
                if matched { matchingProperties.append(property) }
            }
            if !properties.isEmpty && matchingProperties.isEmpty { return nil }
            return WSMProtocol.WindowEntry(windows: locatedWindows.map { entry in
                let id = UInt32(truncatingIfNeeded: entry.0) & WSMProtocol.windowMask
                return entry.1 ? id | WSMProtocol.iconWindowTag : id
            },
                                           matchProperties: matchingProperties)
        }
    }

    private func wsmPropertyValues(window: Window, property: Atom) -> [UInt32]? {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, window, property, 0, 4096, 0, 0,
            &type, &format, &count, &remaining, &data
        )
        defer { if let data { XFree(data) } }
        guard status == 0, type != 0, format == 32, remaining == 0 else { return nil }
        guard count > 0 else { return [] }
        guard let data else { return nil }
        let values = UnsafeRawPointer(data).assumingMemoryBound(to: CLong.self)
        return (0..<Int(count)).map { UInt32(truncatingIfNeeded: values[$0]) }
    }

    private func writeSelectionAtoms(_ atoms: [Atom], request: XSelectionRequestEvent,
                                     propertyType: Atom) -> Bool {
        let property = request.property == 0 ? request.target : request.property
        return atoms.withUnsafeBufferPointer { buffer in
            XChangeProperty(
                display, request.requestor, property, propertyType, 32, 0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            ) != 0
        }
    }

    private func writeSelectionLongs(_ values: [Int], request: XSelectionRequestEvent) -> Bool {
        let property = request.property == 0 ? request.target : request.property
        return values.withUnsafeBufferPointer { buffer in
            XChangeProperty(
                display, request.requestor, property, Atom(19), 32, 0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            ) != 0
        }
    }

    private func convertMultipleSelection(_ request: XSelectionRequestEvent) -> Bool {
        guard let atoms = readSelectionAtoms(request) else { return false }
        var output: [Atom] = []
        var cursor = 0
        while cursor + 1 < atoms.count {
            let target = atoms[cursor]
            var nested = request
            nested.target = target
            nested.property = atoms[cursor + 1]
            let converted: Bool
            if target == targets {
                converted = writeSelectionAtoms(clientCommandSelectionTargets,
                                                request: nested, propertyType: Atom(4))
            } else if target == timestampAtom {
                converted = writeSelectionLongs([Int(request.time)], request: nested)
            } else {
                converted = processSelectionCommand(nested)
            }
            output.append(target)
            output.append(converted ? nested.property : 0)
            cursor += 2
        }
        let property = request.property == 0 ? request.target : request.property
        var resultRequest = request
        resultRequest.property = property
        return writeSelectionAtoms(output, request: resultRequest, propertyType: atomPair)
    }

    private var clientCommandSelectionTargets: [Atom] {
        [targets, multiple, timestampAtom]
            + wsmTransport.supportedTargets.filter {
                $0 != targets && $0 != multiple && $0 != timestampAtom
            }
            + [
                motifWmDefineCommand, motifWmIncludeCommand,
                motifWmRemoveCommand, motifWmEnableCommand,
                motifWmDisableCommand, motifWmRenameCommand,
                motifWmInvokeCommand, motifWmRequestCommand,
            ]
    }

    private func processSelectionCommand(_ request: XSelectionRequestEvent) -> Bool {
        guard let bytes = readSelectionBytes(request) else { return false }
        var decoder = SelectionDecoder(bytes)
        switch request.target {
        case motifWmDefineCommand:
            guard let id = decoder.card32(), let selection = decoder.card32(),
                  let parent = decoder.card32(), let name = decoder.string(),
                  let label = decoder.string() else { return false }
            clientCommandRegistry.define(
                id: id,
                selectionOwner: selection,
                parent: parent,
                name: name,
                label: label,
                notifyWindow: UInt32(request.requestor)
            )
        case motifWmIncludeCommand:
            guard let _ = decoder.card8(), let id = decoder.card32(),
                  let _ = decoder.card32(), let count = decoder.card32() else { return false }
            for _ in 0..<Int(count) {
                guard let encoded = decoder.card32() else { return false }
                clientCommandRegistry.include(id, client: encoded & 0x3FFF_FFFF)
            }
        case motifWmRemoveCommand, motifWmEnableCommand, motifWmDisableCommand:
            guard let id = decoder.card32() else { return false }
            if request.target == motifWmRemoveCommand {
                clientCommandRegistry.remove(id)
            } else {
                clientCommandRegistry.setEnabled(
                    request.target == motifWmEnableCommand,
                    id: id,
                    for: nil
                )
            }
        case motifWmRenameCommand:
            guard let id = decoder.card32(), let label = decoder.string() else { return false }
            clientCommandRegistry.rename(id, to: label)
        case motifWmRequestCommand:
            let bytes = Array(clientCommandRegistry.commands.values.sorted { $0.id < $1.id }.map {
                "\($0.id)|\($0.selectionOwner)|\($0.parent)|\($0.name)|\($0.label)|\($0.enabled ? 1 : 0)"
            }.joined(separator: "\n").utf8)
            return bytes.withUnsafeBufferPointer { buffer in
                XChangeProperty(
                    display, request.requestor,
                    request.property == 0 ? request.target : request.property,
                    utf8String, 8, 0, buffer.baseAddress, Int32(buffer.count)
                ) != 0
            }
        default:
            return false
        }
        return true
    }

    private func readSelectionBytes(_ request: XSelectionRequestEvent) -> [UInt8]? {
        guard request.property != 0 else { return nil }
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var pointer: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, request.requestor, request.property, 0, 1 << 16, 1, 0,
            &type, &format, &count, &remaining, &pointer
        )
        defer { if let pointer { XFree(pointer) } }
        guard status == 0, type == request.selection, remaining == 0,
              format == 8, let pointer else { return nil }
        return Array(UnsafeBufferPointer(start: pointer, count: Int(count)))
    }

    private func readSelectionAtoms(_ request: XSelectionRequestEvent) -> [Atom]? {
        let property = request.property == 0 ? request.target : request.property
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var pointer: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, request.requestor, property, 0, 1 << 16, 1, atomPair,
            &type, &format, &count, &remaining, &pointer
        )
        defer { if let pointer { XFree(pointer) } }
        guard status == 0, type == atomPair, format == 32, remaining == 0,
              count.isMultiple(of: 2), let pointer else { return nil }
        let words = UnsafeRawPointer(pointer).assumingMemoryBound(to: CLong.self)
        return (0..<Int(count)).map { Atom(truncatingIfNeeded: words[$0]) }
    }

    private struct SelectionDecoder {
        private let bytes: [UInt8]
        private var offset = 0
        init(_ bytes: [UInt8]) { self.bytes = bytes }

        mutating func card8() -> UInt8? {
            guard offset < bytes.count else { return nil }
            defer { offset += 1 }
            return bytes[offset]
        }

        mutating func card32() -> UInt32? {
            guard offset + 4 <= bytes.count else { return nil }
            let value = UInt32(bytes[offset]) << 24
                | UInt32(bytes[offset + 1]) << 16
                | UInt32(bytes[offset + 2]) << 8
                | UInt32(bytes[offset + 3])
            offset += 4
            return value
        }

        mutating func string() -> String? {
            guard offset < bytes.count, let length = card32(),
                  offset + Int(length) <= bytes.count else { return nil }
            let value = bytes[offset..<(offset + Int(length))]
            offset += Int(length)
            return String(decoding: value, as: UTF8.self)
        }
    }

    private func writeUtf8(_ value: String, to window: Window, property: Atom) {
        let bytes = Array(value.utf8)
        bytes.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display, window, property, utf8String, 8, 0,
                buffer.baseAddress, Int32(buffer.count)
            )
        }
    }

    private func loadSession() {
        do {
            guard let state = try sessionStore.load() else { return }
            restoredSessionWindows = state.windows
            if workspaces.contains(state.currentWorkspace) {
                _ = workspaces.select(state.currentWorkspace)
            }
        } catch {
            report("cannot load session \(sessionStore.fileURL.path): \(error)")
        }
    }

    @discardableResult
    private func saveSession() -> Bool {
        sessionSavePending = false
        let states = windows.values.compactMap { managed -> WindowSessionState? in
            let geometry = currentFrameRect(managed)
            let identifier = readStringProperty(smClientId, from: managed.client)
                ?? readStringProperty(wmClientId, from: managed.client)
                ?? readCommand(from: managed.client).joined(separator: "\0")
            guard !identifier.isEmpty else { return nil }
            return WindowSessionState(
                clientIdentifier: identifier,
                title: managed.title,
                command: readCommand(from: managed.client),
                x: geometry.x,
                y: geometry.y,
                width: managed.clientWidth,
                height: managed.clientHeight,
                workspace: managed.workspace,
                occupiedWorkspaces: managed.occupiedWorkspaces?.sorted(),
                minimized: managed.minimized,
                maximized: managed.restoreGeometry != nil
            )
        }
        do {
            try sessionStore.save(
                WmSessionState(currentWorkspace: workspaces.current, windows: states)
            )
            return true
        } catch {
            report("cannot save session \(sessionStore.fileURL.path): \(error)")
            return false
        }
    }

    private func restoreSessionState(for managed: ManagedWindow) {
        let identifier = readStringProperty(smClientId, from: managed.client)
            ?? readStringProperty(wmClientId, from: managed.client)
            ?? readCommand(from: managed.client).joined(separator: "\0")
        guard let index = restoredSessionWindows.firstIndex(where: {
            (!$0.clientIdentifier.isEmpty && $0.clientIdentifier == identifier)
                || (!$0.command.isEmpty && $0.command == readCommand(from: managed.client))
                || (!$0.title.isEmpty && $0.title == managed.title)
        }) else { return }
        let state = restoredSessionWindows.remove(at: index)
        managed.restoredFromSession = true
        managed.workspace = state.workspace
        managed.occupiedWorkspaces = state.occupiedWorkspaces.map(Set.init) ?? state.workspace.map { Set([$0]) }
        managed.minimized = state.minimized
        managed.clientWidth = max(1, state.width)
        managed.clientHeight = max(1, state.height)
        let metrics = managed.policy.metrics
        applyGeometry(
            managed,
            frame: FrameRect(
                x: state.x,
                y: state.y,
                width: managed.clientWidth + metrics.border * 2,
                height: managed.clientHeight + metrics.titleHeight + metrics.border * 2
            )
        )
        if state.maximized && !state.minimized {
            maximize(managed)
        }
    }

    private func readStringProperty(_ property: Atom, from window: Window) -> String? {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display,
            window,
            property,
            0,
            4096,
            0,
            0,
            &type,
            &format,
            &count,
            &remaining,
            &data
        )
        defer { if let data { XFree(data) } }
        guard status == 0, format == 8, count > 0, let data else { return nil }
        let value = String(decoding: UnsafeBufferPointer(start: data, count: Int(count)), as: UTF8.self)
        return value.split(separator: "\0", omittingEmptySubsequences: true).first.map(String.init)
    }

    private func readCommand(from window: Window) -> [String] {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display,
            window,
            wmCommand,
            0,
            65536,
            0,
            0,
            &type,
            &format,
            &count,
            &remaining,
            &data
        )
        defer { if let data { XFree(data) } }
        guard status == 0, format == 8, count > 0, let data else { return [] }
        return UnsafeBufferPointer(start: data, count: Int(count))
            .split(separator: 0)
            .map { String(decoding: $0, as: UTF8.self) }
    }

    private func launch(_ command: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        do {
            try process.run()
        } catch {
            report("cannot execute \(command): \(error)")
        }
    }

    private func functionWindowTarget(
        _ specification: String?,
        fallback: ManagedWindow?
    ) -> ManagedWindow? {
        guard let specification else { return fallback }
        let value = specification.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty || value == "within" || value == "freeFamily" { return fallback }
        guard value.hasPrefix("-client") else {
            report("unsupported f.raise/f.lower client selector: \(value)")
            return nil
        }
        let query = value.dropFirst("-client".count)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        guard !query.isEmpty,
              let match = windows.values.first(where: {
                  $0.title.localizedCaseInsensitiveCompare(query) == .orderedSame
                    || $0.title.localizedCaseInsensitiveContains(query)
              }) else {
            report("f.raise/f.lower could not find client '\(query)'")
            return nil
        }
        return match
    }

    private func refreshWorkspaceWindows() {
        XClearArea(display, root, 0, 0, 0, 0, 1)
        for managed in windows.values where isVisible(managed) && !managed.minimized {
            XClearArea(display, managed.client, 0, 0, 0, 0, 1)
            draw(managed)
        }
        for managed in windows.values { managed.icon?.render(active: managed.active) }
        for box in iconBoxes.values { box.render() }
    }

    private func refreshWindowTree(_ window: Window) {
        XClearArea(display, window, 0, 0, 0, 0, 1)
        var treeRoot: Window = 0
        var parent: Window = 0
        var children: UnsafeMutablePointer<Window>?
        var count: UInt32 = 0
        guard XQueryTree(display, window, &treeRoot, &parent, &children, &count) != 0,
              let children else { return }
        defer { XFree(children) }
        for index in 0..<Int(count) {
            refreshWindowTree(children[index])
        }
    }

    private func beginInteractiveConfiguration(_ managed: ManagedWindow, resize: Bool) {
        guard resize ? managed.policy.canResize : managed.policy.canMove else { return }
        var rootWindow: Window = 0
        var child: Window = 0
        var rootX: Int32 = 0
        var rootY: Int32 = 0
        var childX: Int32 = 0
        var childY: Int32 = 0
        var mask: UInt32 = 0
        guard XQueryPointer(
            display,
            root,
            &rootWindow,
            &child,
            &rootX,
            &rootY,
            &childX,
            &childY,
            &mask
        ) != 0,
              XGrabPointer(
                display,
                root,
                0,
                UInt32(XEventMask.pointerMotion | XEventMask.buttonRelease),
                1,
                1,
                0,
                0,
                0
              ) == 0 else {
            report("cannot start interactive \(resize ? "resize" : "move")")
            return
        }
        let geometry = currentFrameRect(managed)
        drag = DragOperation(
            client: managed.client,
            mode: resize
                ? .resize(ResizeEdges(left: false, right: true, top: false, bottom: true))
                : .move,
            startRootX: Int(rootX),
            startRootY: Int(rootY),
            origin: geometry,
            initial: geometry,
            latest: geometry
        )
        showFeedback(for: managed, geometry: geometry, option: resize ? .resize : .move)
    }

    private func beginInteractivePlacement(_ managed: ManagedWindow) {
        var rootWindow: Window = 0
        var child: Window = 0
        var rootX: Int32 = 0
        var rootY: Int32 = 0
        var childX: Int32 = 0
        var childY: Int32 = 0
        var mask: UInt32 = 0
        guard XQueryPointer(
            display, root, &rootWindow, &child, &rootX, &rootY, &childX, &childY, &mask
        ) != 0,
              XGrabPointer(
                display,
                root,
                0,
                UInt32(XEventMask.pointerMotion | XEventMask.buttonRelease),
                1,
                1,
                0,
                0,
                0
              ) == 0 else {
            report("cannot start interactive window placement")
            return
        }
        guard XGrabKeyboard(display, root, 0, 1, 1, 0) == 0 else {
            XUngrabPointer(display, 0)
            report("cannot grab keyboard for interactive window placement")
            return
        }
        let current = currentFrameRect(managed)
        let proposed = FrameRect(
            x: Int(rootX), y: Int(rootY), width: current.width, height: current.height
        )
        let initial = resources.positionOnScreen ? forceOnScreen(proposed) : proposed
        if resources.moveOpaque { applyGeometry(managed, frame: initial) }
        drag = DragOperation(
            client: managed.client,
            mode: .move,
            startRootX: Int(rootX),
            startRootY: Int(rootY),
            origin: current,
            initial: initial,
            latest: initial,
            interactivePlacement: true
        )
        showFeedback(for: managed, geometry: initial, option: .placement)
    }

    private static func openedResourceDatabase(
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

    private func report(_ message: String) {
        FileHandle.standardError.write(Data("\(applicationIdentity): \(message)\n".utf8))
    }

    private func sameButtonEvent(_ left: XButtonEvent, _ right: XButtonEvent) -> Bool {
        left.type == right.type && left.send_event == right.send_event
            && left.window == right.window && left.root == right.root
            && left.subwindow == right.subwindow && left.time == right.time
            && left.x == right.x && left.y == right.y
            && left.x_root == right.x_root && left.y_root == right.y_root
            && left.state == right.state && left.button == right.button
            && left.same_screen == right.same_screen
    }

    private func unmanage(_ managed: ManagedWindow, destroyed: Bool) {
        guard managed.lifecycle.isManaged else { return }
        if instantTitleTarget == managed.client { closeInstantTitleDialog() }
        if workspacePresenceTarget == managed.client { closeWorkspacePresence() }
        if drag?.client == managed.client {
            let wasInteractivePlacement = drag?.interactivePlacement == true
            drag = nil
            feedback.hide()
            XUngrabPointer(display, 0)
            if wasInteractivePlacement { XUngrabKeyboard(display, 0) }
        }
        let children = windows.values
            .filter { $0.transientFor == managed.client }
            .sorted { $0.client < $1.client }
        updateColormapSubscriptions(for: managed, new: [])
        let wasActive = activeClient == managed.client
        let hadPointerColormap = pointerColormapClient == managed.client
        if hadPointerColormap { pointerColormapClient = nil }
        windows.removeValue(forKey: managed.client)
        // A transient hint describes a relationship; it does not transfer
        // ownership of the child X window to its parent. Keep surviving child
        // clients managed and orphan them if the parent withdraws or dies.
        for child in children { child.transientFor = nil }
        pendingCloseDeadlines.removeValue(forKey: managed.client)
        let anyModifier = UInt32(1 << 15)
        for window in [managed.frame, managed.client] where modalGrabWindows.remove(window) != nil {
            if destroyed && window == managed.client { continue }
            XUngrabButton(display, 0, anyModifier, window)
        }
        windowOrder.removeAll { $0 == managed.client }
        clientListOrder.removeAll { $0 == managed.client }
        if let icon = managed.icon {
            clientForIcon.removeValue(forKey: icon.window)
            icon.close()
        }
        removeFromIconBox(managed)
        for command in clientCommandRegistry.commands.values
            where command.notifyWindow == UInt32(managed.client) {
            clientCommandRegistry.remove(command.id)
        }
        clientForFrame.removeValue(forKey: managed.frame)
        if activeClient == managed.client { activeClient = nil }
        if managed.pixmap != 0 { XFreePixmap(display, managed.pixmap) }
        XFreeGC(display, managed.gc)
        if !destroyed {
            setWMState(managed.client, state: 0)
            XRemoveFromSaveSet(display, managed.client)
            let rect = currentFrameRect(managed)
            let layout = managed.layout
            let offset = gravityOffset(
                managed.windowGravity, layout: layout, borderWidth: managed.originalBorderWidth
            )
            let x = rect.x + layout.clientX - (resources.positionIsFrame ? offset.x : 0)
            let y = rect.y + layout.clientY - (resources.positionIsFrame ? offset.y : 0)
            XSetWindowBorderWidth(display, managed.client, UInt32(managed.originalBorderWidth))
            XReparentWindow(
                display,
                managed.client,
                root,
                Int32(x),
                Int32(y)
            )
        }
        XDestroyWindow(display, managed.frame)
        if managed.active { managed.active = false }
        installModalGrab()
        if activeClient == nil { XDeleteProperty(display, root, netActiveWindow) }
        publishClientList()
        if wasActive, let next = windows.values.first(where: {
            isVisible($0) && !$0.minimized
        }) {
            activate(next)
        } else if wasActive {
            installActiveColormap()
        }
        if hadPointerColormap, focusConfiguration.colormap == .pointer {
            installActiveColormap()
        }
        if !isShuttingDown { sessionSavePending = true }
        if destroyed { _ = managed.lifecycle.destroy() }
        else { _ = managed.lifecycle.withdraw() }
    }
}
