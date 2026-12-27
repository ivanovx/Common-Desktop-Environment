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

enum WMError: Error, CustomStringConvertible {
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

    let wsmTransport: WsmSelectionTransport
    let clientCommandRegistry = ClientCommandRegistry()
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
        atoms = AtomTable(display: display, names: KnownAtoms.names(screen: screen))
        known = KnownAtoms(atoms, screen: screen)
        props = XProperties(display: display, utf8String: atoms["UTF8_STRING"])
        blitter = XImageBlitter(display: display, root: root, visual: visual, depth: depth)
        colors = ColorResolver(display: display, colormap: XDefaultColormap(display, screen))
        renderer = DecorationRenderer(display: display, screen: screen, blitter: blitter, colors: colors)
        feedback = FeedbackWindow(display: display, root: root, visual: visual, blitter: blitter)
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

    /// Releases CDE dtsession's WaitForWM() loop once initialization is complete.
    func notifySessionManagerReady() {
        let sessionInfo = readLongs(
            from: root, property: known.dtSmWindowInfo, type: known.dtSmWindowInfo, limit: 2
        )
        guard sessionInfo.count >= 2, sessionInfo[1] > 0 else { return }

        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.display = display
        event.xclient.window = Window(sessionInfo[1])
        event.xclient.message_type = known.dtSmWmProtocol
        event.xclient.format = 32
        event.xclient.data.l.0 = Int(known.dtWmReady)
        XSendEvent(display, event.xclient.window, 0, 0, &event)
        XFlush(display)
    }

    @discardableResult
    func sendSessionManagerRequest(_ request: Atom) -> Bool {
        let sessionInfo = readLongs(
            from: root, property: known.dtSmWindowInfo, type: known.dtSmWindowInfo, limit: 2
        )
        guard sessionInfo.count >= 2, sessionInfo[1] > 0 else { return false }

        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.display = display
        event.xclient.window = Window(sessionInfo[1])
        event.xclient.message_type = known.dtSmWmProtocol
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
        if stackingChanged { publishClientStackingList() }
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
        event.xclient.message_type = known.signalShutdown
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
        XDeleteProperty(display, root, known.netSupported)
        XDeleteProperty(display, root, known.netClientList)
        XDeleteProperty(display, root, known.netClientListStacking)
        XDeleteProperty(display, root, known.netActiveWindow)
        XDeleteProperty(display, root, known.netSupportingWmCheck)
        destroySupportingWindow()
        XSelectInput(display, root, 0)
        XSync(display, 0)
        renderer.close()
    }

    func report(_ message: String) {
        FileHandle.standardError.write(Data("\(applicationIdentity): \(message)\n".utf8))
    }

}
