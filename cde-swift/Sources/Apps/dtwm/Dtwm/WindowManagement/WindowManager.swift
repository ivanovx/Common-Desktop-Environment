import CDEWork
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

var startupXError: UInt8 = 0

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
    /// The ones the WM itself uses, by name.
    let known: KnownAtoms
    /// Typed ICCCM/EWMH property access.
    let props: XProperties
    /// Window → widget table for menus and dialogs (Expose repair).
    let router = XEventRouter()
    /// EWMH _NET_SUPPORTING_WM_CHECK child window.
    var supportingWindow: Window = 0
    /// The windows that _NET_SHOWING_DESKTOP hid; nil while it is off.
    var hiddenForDesktop: [Window]?
    /// Nil when the X server does not have the extension.
    let shapes: ShapeExtension?
    let resizeSync: SyncExtension?
    /// Timers of the X thread (panel clock, throttled resize, pointer focus,
    /// batched session save). Idle WM = no wakeups.
    let scheduler = TimerScheduler()
    /// Results of background work are delivered to the X thread here.
    let mailbox = MainThreadMailbox()
    /// Serial queue for blocking file I/O (session persistence).
    let fileLoop = SerialLoop()
    /// Frames whose decoration must be repainted when the batch commits.
    var decorationQueue: [Window] = []
    /// Coalesces task-list/workspace refreshes of the built-in front panel.
    var frontPanelDirty = false
    /// Throttled opaque resize: newest target not yet applied.
    var pendingResize: (client: Window, frame: FrameRect, width: Int, height: Int)?
    var lastResizeApplied = Date.distantPast
    /// The newest position of the pointer in a drag, not applied yet.
    var pendingMotion: XMotionEvent?
    /// When the last one was applied (MonotonicClock).
    var lastMotionApplied: UInt64 = 0
    /// Windows whose new title is not painted yet.
    var retitledWindows: Set<Window> = []
    let settings: WMSettings
    /// From `settings`, which are asked for all the time.
    let resources: MwmResources
    let configuration: MwmConfiguration
    var applicationIdentity: String { settings.applicationIdentity }
    let feedback: FeedbackWindow
    var iconBitmapCache: IconBitmapCache?
    var windows: [Window: ManagedWindow] = [:]
    /// The clients from the bottom of the stack to the top, as the X server has them.
    var windowOrder: [Window] {
        if stackingChanged { publishClientStackingList() }
        return stackOrder
    }
    /// `windowOrder` as last read; the X server may be ahead of it while
    /// `stackingChanged` is set.
    var stackOrder: [Window] = []
    /// Coalesces the stacking changes of a batch into one query of the server.
    var stackingChanged = false
    /// The last _NET_CLIENT_LIST_STACKING written.
    var publishedStacking: [Window]?
    var clientListOrder: [Window] = []
    var desktopWindows = DesktopWindows()
    var wsmBackgroundWindow: Window = 0
    var clientForFrame: [Window: Window] = [:]
    var activeClient: Window?
    var pendingCloseDeadlines: [Window: Date] = [:]
    var pointerColormapClient: Window?
    var drag: DragOperation? {
        didSet { if drag == nil { pendingMotion = nil } }
    }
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
    lazy var applications = InstalledApplications(scheduler: scheduler, mailbox: mailbox)
    lazy var desktopIcons = DesktopIconCache(cdeIconDirectories: desktopActionController.loader.iconDirectories())
    var popupTarget: ManagedWindow?
    /// The open dialogs, each with the window it is about.
    var workspacePresence: (dialog: WorkspacePresenceDialog, client: Window)?
    var instantTitle: (dialog: InstantTitleDialog, client: Window)?
    var versionDialog: VersionDialog?
    var frontPanel: FrontPanel?
    /// The panel applets (clock, keyboard, network, ...) and the menu of one.
    var appletTray: AppletTray?
    var appletMenu: (menu: CascadeMenu, actions: [() -> Void])?
    /// Icons of other programs in the panel.
    var systemTray: SystemTray?
    /// The notifications on the screen; made with the first one.
    var notifications: NotificationPresenter?
    /// XKB events (keyboard group changes) arrive with this code; -1 without XKB.
    var xkbEventBase: Int32 = -1
    /// The session bus: the Control Panel and the panel talk on it.
    var desktopBus: DesktopBus?
    var desktopBusTried = false
    /// Shared by the front panel and `f.action`, so the files are read once.
    let desktopActionController = FrontPanelController()
    /// The submenus of client commands in the open menu.
    var clientCommandMenus: [String: MwmMenu] = [:]
    var focusConfiguration = FocusConfiguration()
    var modalGrabWindows: Set<Window> = []
    let colormaps: ColormapTracker
    var focusPriority: UInt64 = 0
    var pendingPointerFocus: (client: Window, deadline: Date)?
    let sessionStore: SessionStore
    var sessionInterop: SessionInterop?
    var restoredSessionWindows: [WindowSessionState] = []
    var selectionOwners: Set<Atom> = []

    let wsmTransport: WsmSelectionTransport
    let clientCommandRegistry = ClientCommandRegistry()
    var workspaces = WorkspaceState()
    var cdeBridge: CdeWorkspaceBridge?
    var lastUserTime: Time = 0
    var shouldQuit = false
    var isShuttingDown = false
    var sessionSavePending = false

    /// One screen of the display; with `multiScreen` others have their own.
    init(screen: Int32, options: WMCommandLineOptions, applicationIdentity: String, multiScreen: Bool) throws {
        guard let display = XOpenDisplay(options.displayName) else {
            throw WMError.displayUnavailable(options.displayName)
        }
        // Install a non-terminating X error handler before constructing X
        // resources, or Xlib's own handler would end the process.
        installWindowManagerXErrorHandler(applicationIdentity: applicationIdentity)
        if options.synchronous { _ = XSynchronize(display, 1) }
        self.display = display
        self.screen = screen
        do {
            guard screen >= 0, screen < XScreenCount(display) else {
                throw WMError.displayUnavailable(options.displayName)
            }
            settings = try WMSettings(display: display, screen: screen, options: options,
                                      applicationIdentity: applicationIdentity)
        } catch {
            XCloseDisplay(display)
            throw error
        }
        resources = settings.resources
        configuration = settings.configuration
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
        atoms = AtomTable(display: display, names: KnownAtoms.names(screen: screen))
        known = KnownAtoms(atoms, screen: screen)
        props = XProperties(display: display, utf8String: atoms["UTF8_STRING"])
        colormaps = ColormapTracker(display: display, screen: screen)
        shapes = ShapeExtension(display: display)
        resizeSync = SyncExtension(display: display)
        blitter = XImageBlitter(display: display, root: root, visual: visual, depth: depth)
        colors = ColorResolver(display: display, colormap: XDefaultColormap(display, screen))
        renderer = DecorationRenderer(display: display, screen: screen, blitter: blitter, colors: colors)
        feedback = FeedbackWindow(display: display, root: root, visual: visual, blitter: blitter)
        wsmTransport = WsmSelectionTransport(display: display, screen: screen, root: root, props: props)
        let configuredWorkspaceNames = resources.workspaceList
        workspaces = WorkspaceState(
            count: resources.effectiveWorkspaceCount,
            names: configuredWorkspaceNames.isEmpty ? nil : configuredWorkspaceNames
        )
        if let initialWorkspace = resources.initialWorkspace,
           let initialIndex = workspaces.index(named: initialWorkspace) {
            _ = workspaces.select(initialIndex)
        }
        if resources.dtLite { settings.prependDesktopPrograms() }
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

    deinit {
        cdeBridge = nil
        workspacePresence?.dialog.close()
        workspacePresence = nil
        instantTitle?.dialog.close()
        instantTitle = nil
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

    func report(_ message: String) {
        FileHandle.standardError.write(Data("\(applicationIdentity): \(message)\n".utf8))
    }
}
