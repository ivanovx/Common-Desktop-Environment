import CDEGeometry
import CDEText
import CCairo
import CDEBus
import CX11
import DtPanelCore
import Foundation
import MotifControls
import MotifDesktop
import MotifDtSvc
import MotifGraphics
import MotifX11
#if canImport(Glibc)
import Glibc
#endif

final class PanelApp {
    let options: Options
    let config: FpConfiguration
    /// Many files, read for the first click and not to show the panel.
    private(set) lazy var actions = options.demo ? ActionRegistry() : ActionRegistry(loader: loader)
    private let loader: FpLoader
    let locator: IconLocator
    let canvas: PixmapCanvas
    let desktop: DesktopProperties
    let workspaces: WorkspaceClient
    var state = PanelState()

    var metrics: PanelMetrics
    var layout: PanelLayout
    var windowWidth = 1
    var windowHeight = 1

    var workspaceCount: Int
    var currentWorkspace = 0
    var workspaceNames: [String] = []
    var cdeWmWindow: Window?
    var cdeWorkspaces: [Int] = []
    var cdeWorkspaceInfoAtoms: Set<Atom> = []
    var clients: [DesktopClient] = []
    /// Of the windows in the client list, which all report their changes.
    var clientProperties: [Window: ClientProperties] = [:]
    var workspaceRootAtoms: Set<Atom> = []
    var clientListRootAtoms: Set<Atom> = []
    var cdeWorkspaceAtoms: Set<Atom> = []
    var clientStateAtoms: Set<Atom> = []
    var clientTitleAtoms: Set<Atom> = []
    var workspaceRefreshPending = false
    var clientRefreshPending = false
    /// A title changed while "titles" holds the next look at them back.
    var titleRefreshPending = false
    var taskWindowOffset = 0
    var lastActiveWindow: Int?

    var pressed: LayoutItem.Kind?
    var lastClick: (kind: LayoutItem.Kind, time: Date)?
    var popup: Popup?
    /// Launch menu: the same CascadeMenu, entries and icons as dtwm's panel.
    var launchMenu: CascadeMenu?
    var launchModel: LaunchMenuModel?
    /// The open menu is the one of the right button, not the Launch menu.
    var isPanelMenu = false
    let router = XEventRouter()
    let mailbox = MainThreadMailbox()
    let scheduler = TimerScheduler()
    private(set) lazy var applications = InstalledApplications(scheduler: scheduler, mailbox: mailbox)
    lazy var blitter = XImageBlitter(display: canvas.display, root: canvas.root,
                                             visual: canvas.visual, depth: canvas.depth)
    lazy var menuIcons = DesktopIconCache(cdeIconDirectories: locator.directories)
    /// What the Launch button shows, and the width that takes.
    var launchFace = LaunchButtonFace.both
    var launchContent = LaunchButtonContent(label: "Launch", logo: nil)
    var launchWidth = PanelLayout.launchTextWidth
    var settingsBus: DesktopBus?
    var animations: [String: (start: Date, animation: Animation)] = [:]
    /// When the busy light goes off; nil while it is off.
    var busyEnd: Date?
    var iconCache: [String: IconSurface?] = [:]
    /// What the panel and the open subpanel show.
    var scene = PaintedScene<PanelLook>()
    var popupScene = PaintedScene<PanelLook>()
    private var running = true
    var needsRedraw = true

    init?(options: Options, config: FpConfiguration, loader: FpLoader) {
        self.options = options
        self.config = config
        self.loader = loader
        self.locator = IconLocator(directories: options.iconDirs + loader.iconDirectories())

        guard let display = XOpenDisplay(options.displayName) else {
            FileHandle.standardError.write(Data("dtpanel: не мога да отворя X дисплея\n".utf8))
            return nil
        }
        panelXErrorApplication = "dtpanel"
        installPanelXErrorHandlers()
        guard let c = PixmapCanvas(display: display) else {
            XCloseDisplay(display)
            return nil
        }
        canvas = c
        let desktop = DesktopProperties(display: display, root: c.root)
        self.desktop = desktop
        workspaces = WorkspaceClient(display: display, root: c.root)
        workspaceRootAtoms = Set([
            "_MOTIF_WM_INFO", "_NET_NUMBER_OF_DESKTOPS", "_NET_CURRENT_DESKTOP", "_NET_DESKTOP_NAMES",
        ].map { desktop.atom($0) })
        clientListRootAtoms = Set([
            "_NET_CLIENT_LIST", "_NET_CLIENT_LIST_STACKING", "_NET_ACTIVE_WINDOW",
        ].map { desktop.atom($0) })
        cdeWorkspaceAtoms = Set([
            "_DT_WORKSPACE_LIST", "_DT_WORKSPACE_CURRENT",
        ].map { desktop.atom($0) })
        clientStateAtoms = Set([
            "_NET_WM_STATE", "_NET_WM_DESKTOP", "_NET_WM_WINDOW_TYPE",
        ].map { desktop.atom($0) })
        clientTitleAtoms = Set([
            "_NET_WM_VISIBLE_NAME", "_NET_WM_NAME", "WM_NAME",
        ].map { desktop.atom($0) })
        let wsCount = options.workspaces ?? 4   // Dtwm.defs: workspaceCount 4 на екран 0
        workspaceCount = wsCount
        // The JDS panel is a compact taskbar. CDE controls remain data-driven,
        // but their launcher glyphs use the 16px icon tier at this height.
        metrics = PanelMetrics(iconSize: 16, labelHeight: 0, workspaceButtonWidth: 20)
        layout = PanelLayout.dock(config, metrics: metrics, workspaceCount: wsCount,
                                  displayWidth: c.screenWidth, activeWindowCount: 0)
    }

    // MARK: - Стартиране

    func run() {
        setupWindow()
        readWorkspaces()
        readClients()
        relayoutIfNeeded()
        readPanelSettings()
        observePanelSettings()
        startClock()
        startMonitors()
        watchApplications()

        if let limit = options.screenshotAfter {
            scheduler.schedule("screenshot", after: limit) { [unowned self] in running = false }
        }
        X11EventLoop(display: canvas.display, sources: [applications.source].compactMap { $0 }, scheduler: scheduler, mailbox: mailbox) { [unowned self] event in
            handle(&event)
        }
        .run(while: { running }, onBatchEnd: {
            flushPendingWindowRefresh()
            if needsRedraw { redraw() }
            scheduleRedraws()
        })
        closePopup()
        closeStartMenu()
        settingsBus?.close()
        if canvas.window != 0 {
            XDestroyWindow(canvas.display, canvas.window)
            XFlush(canvas.display)
        }
        canvas.close()
        XCloseDisplay(canvas.display)
    }

    /// The redraws nobody else asks for: running animations and the end of
    /// the busy light.
    private func scheduleRedraws() {
        if let frame = nextAnimationFrame() {
            scheduler.schedule("animation", after: max(0.001, frame.timeIntervalSinceNow)) { [unowned self] in needsRedraw = true }
        }
        if let busyEnd {
            scheduler.schedule("busy", after: busyEnd.timeIntervalSinceNow) { [unowned self] in
                self.busyEnd = nil
                needsRedraw = true
            }
        }
    }

    private func setupWindow() {
        let mask = XEventMask.buttonPress | XEventMask.buttonRelease | XEventMask.pointerMotion
            | XEventMask.exposure | XEventMask.structureNotify
        windowWidth = layout.width
        windowHeight = layout.height
        let x = 0
        let y = canvas.screenHeight - windowHeight
        let win = canvas.makeWindow(x: x, y: y, width: windowWidth, height: windowHeight,
                                    overrideRedirect: false,
                                background: Palette.background, eventMask: mask)
        canvas.attach(window: win, width: windowWidth, height: windowHeight)

        XStoreName(canvas.display, win, config.panel.name)
        var hint = XClassHint(res_name: strdup("dtpanel"), res_class: strdup("FrontPanel"))
        XSetClassHint(canvas.display, win, &hint)
        free(hint.res_name)
        free(hint.res_class)

        // EWMH: панелът е „док“ на всички работни пространства
        desktop.setAtoms(win, "_NET_WM_WINDOW_TYPE", ["_NET_WM_WINDOW_TYPE_DOCK"])
        desktop.setAtoms(win, "_NET_WM_STATE", ["_NET_WM_STATE_STICKY", "_NET_WM_STATE_ABOVE"])
        desktop.setCardinals(win, "_NET_WM_DESKTOP", [0xFFFF_FFFF])
        workspaces.setWorkspaces(nil, of: win)

        XSelectInput(canvas.display, canvas.root,
                     XEventMask.propertyChange | XEventMask.substructureNotify | XEventMask.structureNotify)
        XMapRaised(canvas.display, win)
        publishStrut(x: x)
        XFlush(canvas.display)
    }

    /// Резервира място в долния край на екрана (_NET_WM_STRUT_PARTIAL).
    func publishStrut(x: Int) {
        guard !options.noWM else { return }
        let bottom = DisplayScale.physical(windowHeight)
        desktop.setCardinals(canvas.window, "_NET_WM_STRUT_PARTIAL",
                            [0, 0, 0, bottom, 0, 0, 0, 0, 0, 0, DisplayScale.physical(x), DisplayScale.physical(x + windowWidth) - 1])
        desktop.setCardinals(canvas.window, "_NET_WM_STRUT", [0, 0, 0, bottom])
    }
}
