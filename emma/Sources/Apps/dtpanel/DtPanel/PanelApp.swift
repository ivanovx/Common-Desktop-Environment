import EDSGeometry
import EDSText
import CCairo
import EDSBus
import CX11
import DtPanelCore
import Foundation
import MotifControls
import MotifDesktop
import MotifDtSvc
import MotifGraphics
import MotifTheme
import MotifX11
#if canImport(Glibc)
import Glibc
#endif

final class PanelApp {
    let options: Options
    /// Where the logo of the Launch button and the icons of its menu are.
    let iconDirectories: [String]
    let canvas: PixmapCanvas
    let desktop: DesktopProperties
    let workspaces: WorkspaceClient
    /// The time that the clock shows.
    var now = Date()

    var layout: PanelLayout
    var windowWidth = 1
    var windowHeight = 1

    var workspaceCount: Int
    var currentWorkspace = 0
    var workspaceNames: [String] = []
    var edsWmWindow: Window?
    var edsWorkspaces: [Int] = []
    var edsWorkspaceInfoAtoms: Set<Atom> = []
    var clients: [DesktopClient] = []
    /// Of the windows in the client list, which all report their changes.
    var clientProperties: [Window: ClientProperties] = [:]
    var workspaceRootAtoms: Set<Atom> = []
    var clientListRootAtoms: Set<Atom> = []
    var edsWorkspaceAtoms: Set<Atom> = []
    var clientStateAtoms: Set<Atom> = []
    var clientTitleAtoms: Set<Atom> = []
    var workspaceRefreshPending = false
    var clientRefreshPending = false
    /// A title changed while "titles" holds the next look at them back.
    var titleRefreshPending = false
    var taskWindowOffset = 0
    var lastActiveWindow: Int?

    var pressed: LayoutItem.Kind?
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
    lazy var menuIcons = DesktopIconCache(edsIconDirectories: iconDirectories)
    /// What the Launch button shows, and the width that takes.
    var launchFace = LaunchButtonFace.both
    var launchContent = LaunchButtonContent(label: "Launch", logo: nil)
    var launchWidth = PanelLayout.launchTextWidth
    var settingsBus: DesktopBus?
    /// What the panel shows.
    var scene = PaintedScene<PanelLook>()
    private var running = true
    var needsRedraw = true

    init?(options: Options) {
        self.options = options
        iconDirectories = options.iconDirs + FpLoader().iconDirectories()

        guard let display = XOpenDisplay(options.displayName) else {
            FileHandle.standardError.write(Data("dtpanel: cannot open the X display\n".utf8))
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
        edsWorkspaceAtoms = Set([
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
        layout = PanelLayout.dock(workspaceCount: wsCount,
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
        })
        closeStartMenu()
        settingsBus?.close()
        if canvas.window != 0 {
            XDestroyWindow(canvas.display, canvas.window)
            XFlush(canvas.display)
        }
        canvas.close()
        XCloseDisplay(canvas.display)
    }

    /// The clock has no seconds, so it is drawn when the minute changes.
    private func startClock() {
        now = Date()
        needsRedraw = true
        let elapsed = now.timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
        scheduler.schedule("clock", after: max(1, 60 - elapsed)) { [unowned self] in startClock() }
    }

    private func setupWindow() {
        let mask = XEventMask.buttonPress | XEventMask.buttonRelease
            | XEventMask.exposure | XEventMask.structureNotify
        windowWidth = layout.width
        windowHeight = layout.height
        let x = 0
        let y = canvas.screenHeight - windowHeight
        let win = canvas.makeWindow(x: x, y: y, width: windowWidth, height: windowHeight,
                                    overrideRedirect: false,
                                background: PixelColor(JDSTheme.panelMiddle), eventMask: mask)
        canvas.attach(window: win, width: windowWidth, height: windowHeight)

        XStoreName(canvas.display, win, "FrontPanel")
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
