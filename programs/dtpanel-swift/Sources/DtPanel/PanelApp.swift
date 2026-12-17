import CCairo
import CX11
import DtPanelCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

private var panelXErrorApplication = "dtpanel"
private let panelXErrorLock = NSLock()
private var panelXErrorCounts: [UInt8: Int] = [:]

private func panelXErrorOccurrence(_ code: UInt8) -> (shouldLog: Bool, count: Int) {
    panelXErrorLock.lock()
    defer { panelXErrorLock.unlock() }
    let count = panelXErrorCounts[code, default: 0] + 1
    panelXErrorCounts[code] = count
    return (count <= 8 || count.isMultiple(of: 100), count)
}

private func installPanelXErrorHandlers() {
    _ = XSetErrorHandler { display, error in
        guard let display, let error else { return 0 }
        let occurrence = panelXErrorOccurrence(error.pointee.error_code)
        guard occurrence.shouldLog else { return 0 }
        var description = [CChar](repeating: 0, count: 256)
        XGetErrorText(display, Int32(error.pointee.error_code), &description, Int32(description.count))
        let report = """
        \(panelXErrorApplication): X error: \(String(cString: description))
          request=\(error.pointee.request_code).\(error.pointee.minor_code) resource=0x\(String(error.pointee.resourceid, radix: 16)) serial=\(error.pointee.serial) occurrence=\(occurrence.count)

        """
        FileHandle.standardError.write(Data(report.utf8))
        return 0
    }
    _ = XSetIOErrorHandler { display in
        let name: String
        if let display, let value = XDisplayString(display) {
            name = String(cString: value)
        } else {
            name = "(unknown)"
        }
        FileHandle.standardError.write(Data("dtpanel: X connection lost on display \(name)\n".utf8))
        _exit(1)
    }
}

struct Options {
    var fpFiles: [String] = []
    var iconDirs: [String] = []
    var displayName: String?
    var dump = false
    var demo = false
    var stats = false
    var noWM = false          // не публикува EWMH strut; панелът остава фиксиран
    var workspaces: Int?
    var screenshotAfter: Double?   // за автоматични тестове: след N секунди излиза
}

/// Изскачащ подпанел (override-redirect прозорец над контрола).
private struct Popup {
    var canvas: XCanvas
    var node: SubpanelNode
    var cells: [Rect]
    var titleHeight: Int
    var owner: LayoutItem.Kind
    var hover: Int?
}

private struct DesktopClient {
    var window: Window
    var title: String
    var isActive: Bool
    var isMinimized: Bool
}

final class PanelApp {
    private let options: Options
    private let config: FpConfiguration
    private let actions: ActionRegistry
    private let locator: IconLocator
    private let canvas: XCanvas
    private let applicationGroups: [DesktopApplicationGroup]
    private let state = PanelState()

    private var metrics: PanelMetrics
    private var layout: PanelLayout
    private var windowWidth = 1
    private var windowHeight = 1
    private let statusHeight: Int

    private var workspaceCount: Int
    private var currentWorkspace = 0
    private var workspaceNames: [String] = []
    private var cdeWmWindow: Window?
    private var cdeWorkspaces: [Int] = []
    private var cdeWorkspaceInfoAtoms: Set<Atom> = []
    private var clients: [DesktopClient] = []
    private var observedClientWindows: Set<Window> = []
    private var workspaceRootAtoms: Set<Atom> = []
    private var clientListRootAtoms: Set<Atom> = []
    private var cdeWorkspaceAtoms: Set<Atom> = []
    private var clientStateAtoms: Set<Atom> = []
    private var workspaceRefreshPending = false
    private var clientRefreshPending = false
    private var taskWindowOffset = 0
    private var lastActiveWindow: Int?

    private var pressed: LayoutItem.Kind?
    private var lastClick: (kind: LayoutItem.Kind, time: Date)?
    private var popup: Popup?
    /// Launch menu: the same CascadeMenu, entries and icons as dtwm's panel.
    private var launchMenu: CascadeMenu?
    private var launchModel: LaunchMenuModel?
    private let router = XEventRouter()
    private let mailbox = MainThreadMailbox()
    private lazy var blitter = XImageBlitter(display: canvas.display, root: canvas.root,
                                             visual: canvas.visual, depth: canvas.depth)
    private lazy var menuIcons = DesktopIconCache(cdeIconDirectories: locator.directories)
    private let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.setLocalizedDateFormatFromTemplate("EEE d MMM y")
        return formatter
    }()
    private var animations: [String: (start: Date, animation: Animation)] = [:]
    private var busyUntil = Date.distantPast
    private var iconCache: [String: RGBAImage?] = [:]
    private var tasks: [Task<Void, Never>] = []
    private var running = true
    private var needsRedraw = true

    init?(options: Options, config: FpConfiguration, actions: ActionRegistry, iconDirs: [String],
          applicationGroups: [DesktopApplicationGroup]) {
        self.options = options
        self.config = config
        self.actions = actions
        self.locator = IconLocator(directories: iconDirs)
        self.applicationGroups = applicationGroups

        guard let display = XOpenDisplay(options.displayName) else {
            FileHandle.standardError.write(Data("dtpanel: не мога да отворя X дисплея\n".utf8))
            return nil
        }
        panelXErrorApplication = "dtpanel"
        installPanelXErrorHandlers()
        guard let c = XCanvas(display: display) else {
            XCloseDisplay(display)
            return nil
        }
        canvas = c
        workspaceRootAtoms = Set([
            "_MOTIF_WM_INFO", "_NET_NUMBER_OF_DESKTOPS", "_NET_CURRENT_DESKTOP", "_NET_DESKTOP_NAMES",
        ].map { c.atom($0) })
        clientListRootAtoms = Set([
            "_NET_CLIENT_LIST", "_NET_CLIENT_LIST_STACKING", "_NET_ACTIVE_WINDOW",
        ].map { c.atom($0) })
        cdeWorkspaceAtoms = Set([
            "_DT_WORKSPACE_LIST", "_DT_WORKSPACE_CURRENT",
        ].map { c.atom($0) })
        clientStateAtoms = Set([
            "_NET_WM_VISIBLE_NAME", "_NET_WM_NAME", "WM_NAME", "_NET_WM_STATE",
            "_NET_WM_DESKTOP", "_NET_WM_WINDOW_TYPE",
        ].map { c.atom($0) })
        // The dock is fixed to 45 px; keep diagnostics from changing its geometry.
        statusHeight = 0

        let wsCount = options.workspaces ?? 4   // Dtwm.defs: workspaceCount 4 на екран 0
        workspaceCount = wsCount
        // The JDS panel is a compact taskbar. CDE controls remain data-driven,
        // but their launcher glyphs use the 16px icon tier at this height.
        metrics = PanelMetrics(iconSize: 16, labelHeight: 0, workspaceButtonWidth: 20)
        layout = PanelLayout.dock(config, metrics: metrics, workspaceCount: wsCount,
                                  displayWidth: c.screenWidth, activeWindowCount: 0)
    }

    deinit {
        for t in tasks { t.cancel() }
    }

    // MARK: - Стартиране

    func run() {
        setupWindow()
        readWorkspaces()
        readClients()
        relayoutIfNeeded(force: true)
        startCollectors()

        let started = Date()
        let fd = XConnectionNumber(canvas.display)
        while running {
            // Never let an X event storm starve the async clock update,
            // redraw, or input from the rest of the desktop.
            var handledEvents = 0
            while handledEvents < 128 && XPending(canvas.display) > 0 {
                var ev = XEvent()
                XNextEvent(canvas.display, &ev)
                handle(&ev)
                handledEvents += 1
            }
            mailbox.drain()
            flushPendingWindowRefresh()
            if state.takeDirty() { needsRedraw = true }
            if needsRedraw { redraw() }
            if let limit = options.screenshotAfter, Date().timeIntervalSince(started) > limit { running = false }

            // Wake for X input and for work posted by the icon decoders.
            var descriptors = [pollfd(fd: fd, events: Int16(POLLIN), revents: 0)]
            if let mailboxDescriptor = mailbox.fileDescriptor {
                descriptors.append(pollfd(fd: mailboxDescriptor, events: Int16(POLLIN), revents: 0))
            }
            let timeout = XPending(canvas.display) > 0 ? 0 : (animations.isEmpty ? 200 : 40)
            _ = poll(&descriptors, nfds_t(descriptors.count), Int32(timeout))
            if !animations.isEmpty { needsRedraw = true }
        }
        for t in tasks { t.cancel() }
        closePopup()
        closeStartMenu()
        if canvas.window != 0 {
            XDestroyWindow(canvas.display, canvas.window)
            XFlush(canvas.display)
        }
        canvas.close()
        XCloseDisplay(canvas.display)
    }

    private func setupWindow() {
        let mask = XConst.buttonPressMask | XConst.buttonReleaseMask | XConst.pointerMotionMask
            | XConst.exposureMask | XConst.structureNotifyMask
        windowWidth = layout.width
        windowHeight = layout.height + statusHeight
        let x = 0
        let y = canvas.screenHeight - windowHeight
        let win = canvas.makeWindow(x: x, y: y, width: windowWidth, height: windowHeight,
                                    overrideRedirect: false, eventMask: mask)
        canvas.attach(window: win, width: windowWidth, height: windowHeight)

        XStoreName(canvas.display, win, config.panel.name)
        var hint = XClassHint(res_name: strdup("dtpanel"), res_class: strdup("FrontPanel"))
        XSetClassHint(canvas.display, win, &hint)
        free(hint.res_name)
        free(hint.res_class)

        // EWMH: панелът е „док“ на всички работни пространства
        canvas.setAtoms(win, "_NET_WM_WINDOW_TYPE", ["_NET_WM_WINDOW_TYPE_DOCK"])
        canvas.setAtoms(win, "_NET_WM_STATE", ["_NET_WM_STATE_STICKY", "_NET_WM_STATE_ABOVE"])
        canvas.setCardinals(win, "_NET_WM_DESKTOP", [0xFFFF_FFFF])
        canvas.setCdeWorkspaceHints(win)

        XSelectInput(canvas.display, canvas.root,
                     XConst.propertyChangeMask | XConst.substructureNotifyMask)
        XMapRaised(canvas.display, win)
        publishStrut(x: x)
        XFlush(canvas.display)
    }

    /// Резервира място в долния край на екрана (_NET_WM_STRUT_PARTIAL).
    private func publishStrut(x: Int) {
        guard !options.noWM else { return }
        let bottom = windowHeight
        canvas.setCardinals(canvas.window, "_NET_WM_STRUT_PARTIAL",
                            [0, 0, 0, bottom, 0, 0, 0, 0, 0, 0, x, x + windowWidth - 1])
        canvas.setCardinals(canvas.window, "_NET_WM_STRUT", [0, 0, 0, bottom])
    }

    // MARK: - Колектори (async/await актьори)

    private func allControls() -> [ControlSpec] {
        var list: [ControlSpec] = []
        for b in config.boxes {
            for n in b.controls {
                list.append(n.control)
                list += n.subpanel?.controls ?? []
            }
        }
        list += config.workspaceSwitch?.controls ?? []
        return list
    }

    private func monitorKey(_ c: ControlSpec) -> String { "\(c.containerName)/\(c.name)" }

    private func startCollectors() {
        let st = state
        let clock = ClockCollector()
        tasks.append(Task.detached { for await d in clock.updates() { st.setNow(d) } })

        for c in allControls() where c.monitorType != .none {
            let path: String?
            switch c.monitorType {
            case .mail: path = c.fileName ?? MailboxLocator.defaultPath()
            case .file: path = c.fileName
            case .none: path = nil
            }
            guard let p = path else { continue }
            let key = monitorKey(c)
            let mon = FileStatusMonitor(path: p)
            tasks.append(Task.detached { for await s in mon.updates(every: 5) { st.setMonitor(key, s) } })
        }

        if options.stats, statusHeight > 0 {
            let collector = SystemStatsCollector()
            tasks.append(Task.detached { for await s in collector.updates(every: 5) { st.setStats(s) } })
        }
    }

    // MARK: - Работни пространства (EWMH)

    private func readWorkspaces() {
        if let info = canvas.longs(of: canvas.root, "_MOTIF_WM_INFO"), info.count >= 2, info[1] != 0,
           let list = canvas.longs(of: Window(info[1]), "_DT_WORKSPACE_LIST"), !list.isEmpty {
            let wm = Window(info[1])
            if cdeWmWindow != wm {
                cdeWmWindow = wm
                XSelectInput(canvas.display, wm, XConst.propertyChangeMask)
            }
            cdeWorkspaces = list
            cdeWorkspaceInfoAtoms = Set(list.compactMap { id in
                guard let name = canvas.atomName(Atom(id)) else { return nil }
                return canvas.atom("_DT_WORKSPACE_INFO_\(name)")
            })
            workspaceCount = list.count
            let current = canvas.longs(of: wm, "_DT_WORKSPACE_CURRENT")?.first
            currentWorkspace = current.flatMap { list.firstIndex(of: $0) } ?? 0
            workspaceNames = list.map { id in
                guard let name = canvas.atomName(Atom(id)) else { return "" }
                return canvas.stringList(of: wm, "_DT_WORKSPACE_INFO_\(name)")?.first ?? name
            }
            return
        }
        cdeWmWindow = nil
        cdeWorkspaces = []
        cdeWorkspaceInfoAtoms.removeAll()
        if options.workspaces == nil, let n = canvas.longs(of: canvas.root, "_NET_NUMBER_OF_DESKTOPS")?.first, n > 0 {
            workspaceCount = n
        }
        currentWorkspace = canvas.longs(of: canvas.root, "_NET_CURRENT_DESKTOP")?.first ?? 0
        workspaceNames = canvas.stringList(of: canvas.root, "_NET_DESKTOP_NAMES") ?? []
    }

    private func relayoutIfNeeded(force: Bool = false) {
        func makeLayout() -> PanelLayout {
            PanelLayout.dock(config, metrics: metrics, workspaceCount: workspaceCount,
                             displayWidth: canvas.screenWidth,
                             activeWindowCount: clients.count,
                             activeWindowOffset: taskWindowOffset)
        }
        var newLayout = makeLayout()
        let visibleTasks = newLayout.items.reduce(into: 0) { count, item in
            if case .activeWindow = item.kind { count += 1 }
        }
        let maximumOffset = max(0, clients.count - visibleTasks)
        if taskWindowOffset > maximumOffset {
            taskWindowOffset = maximumOffset
            newLayout = makeLayout()
        }
        guard force || newLayout != layout else { return }
        layout = newLayout
        let w = layout.width, h = layout.height + statusHeight
        if w != windowWidth || h != windowHeight {
            windowWidth = w
            windowHeight = h
            XResizeWindow(canvas.display, canvas.window, UInt32(w), UInt32(h))
            canvas.resizeBuffer(width: w, height: h)
        }
        XMoveWindow(canvas.display, canvas.window, 0, Int32(canvas.screenHeight - h))
        publishStrut(x: 0)
        needsRedraw = true
    }

    private func readClients() {
        // Client list order is stable as windows are raised. Use stacking order
        // only for WMs that do not publish the EWMH client list.
        let ids = canvas.longs(of: canvas.root, "_NET_CLIENT_LIST")
            ?? canvas.longs(of: canvas.root, "_NET_CLIENT_LIST_STACKING") ?? []
        let desktop = canvas.longs(of: canvas.root, "_NET_CURRENT_DESKTOP")?.first ?? currentWorkspace
        let dockTypes = [Int(canvas.atom("_NET_WM_WINDOW_TYPE_DOCK")),
                         Int(canvas.atom("_NET_WM_WINDOW_TYPE_DESKTOP"))]
        let skipTaskbar = Int(canvas.atom("_NET_WM_STATE_SKIP_TASKBAR"))
        let hidden = Int(canvas.atom("_NET_WM_STATE_HIDDEN"))
        let activeWindow = canvas.longs(of: canvas.root, "_NET_ACTIVE_WINDOW")?.first
        let activeChanged = activeWindow != lastActiveWindow
        lastActiveWindow = activeWindow
        var found: [DesktopClient] = []

        var seen: Set<Int> = []
        var listedWindows: Set<Window> = []
        for id in ids where seen.insert(id).inserted {
            let window = Window(id)
            listedWindows.insert(window)
            if observedClientWindows.insert(window).inserted {
                // Subscribe before reading the title/state so a newly mapped
                // client with a late-arriving WM_NAME is observed as soon as
                // that property is set.
                XSelectInput(canvas.display, window, XConst.propertyChangeMask)
            }
            let types = canvas.longs(of: window, "_NET_WM_WINDOW_TYPE") ?? []
            let states = canvas.longs(of: window, "_NET_WM_STATE") ?? []
            if types.contains(where: { dockTypes.contains($0) }) || states.contains(skipTaskbar) { continue }
            if let windowDesktop = canvas.longs(of: window, "_NET_WM_DESKTOP")?.first,
               windowDesktop != 0xFFFF_FFFF, windowDesktop != desktop { continue }

            let title = canvas.stringList(of: window, "_NET_WM_VISIBLE_NAME")?.first
                ?? canvas.stringList(of: window, "_NET_WM_NAME")?.first
                ?? canvas.stringList(of: window, "WM_NAME")?.first
                ?? ""
            guard !title.isEmpty else { continue }
            found.append(DesktopClient(window: window, title: title,
                                       isActive: activeWindow == id, isMinimized: states.contains(hidden)))
        }
        clients = found
        observedClientWindows.formIntersection(listedWindows)
        if clients.isEmpty { taskWindowOffset = 0 }
        else { taskWindowOffset = min(taskWindowOffset, clients.count - 1) }
        if activeChanged, let activeWindow,
           let activeIndex = clients.firstIndex(where: { Int($0.window) == activeWindow }) {
            let capacityLayout = PanelLayout.dock(
                config, metrics: metrics, workspaceCount: workspaceCount,
                displayWidth: canvas.screenWidth, activeWindowCount: clients.count,
                activeWindowOffset: 0
            )
            let pageSize = max(1, capacityLayout.items.reduce(into: 0) { count, item in
                if case .activeWindow = item.kind { count += 1 }
            })
            taskWindowOffset = (activeIndex / pageSize) * pageSize
        }
    }

    private func scheduleWindowRefresh(workspaces: Bool = false) {
        workspaceRefreshPending = workspaceRefreshPending || workspaces
        clientRefreshPending = true
    }

    /// X property bursts commonly describe one logical state change (client
    /// list, active window, desktop, and window state). Query the server once
    /// after draining the current event batch instead of rescanning every
    /// client for each individual notification.
    private func flushPendingWindowRefresh() {
        if workspaceRefreshPending {
            workspaceRefreshPending = false
            readWorkspaces()
            clientRefreshPending = true
        }
        guard clientRefreshPending else { return }
        clientRefreshPending = false
        readClients()
        relayoutIfNeeded()
        needsRedraw = true
    }

    // MARK: - Събития

    private func handle(_ ev: inout XEvent) {
        if launchMenu != nil, handleLaunchMenuEvent(&ev) { return }
        switch ev.type {
        case XConst.expose:
            if router.route(&ev) { break }
            if ev.xexpose.window == canvas.window { if ev.xexpose.count == 0 { canvas.present() } }
            else if let p = popup, ev.xexpose.window == p.canvas.window { drawPopup(); }

        case XConst.configureNotify:
            if ev.xconfigure.window == canvas.window {
                let expectedY = Int32(canvas.screenHeight - windowHeight)
                if ev.xconfigure.x != 0 || ev.xconfigure.y != expectedY
                    || ev.xconfigure.width != Int32(windowWidth)
                    || ev.xconfigure.height != Int32(windowHeight) {
                    XMoveResizeWindow(canvas.display, canvas.window, 0, expectedY,
                                      UInt32(windowWidth), UInt32(windowHeight))
                }
            }

        case XConst.mapNotify:
            if ev.xmap.window == canvas.window {
                XRaiseWindow(canvas.display, canvas.window)
            } else if !isMenuWindow(ev.xmap.window) {
                scheduleWindowRefresh()
            }

        case XConst.unmapNotify:
            if ev.xunmap.window == canvas.window {
                // Ignore minimize/hide requests: the panel is a persistent dock.
                XMoveWindow(canvas.display, canvas.window, 0,
                            Int32(canvas.screenHeight - windowHeight))
                XMapRaised(canvas.display, canvas.window)
            } else if !isMenuWindow(ev.xunmap.window) {
                scheduleWindowRefresh()
            }

        case XConst.destroyNotify:
            if !isMenuWindow(ev.xdestroywindow.window) {
                observedClientWindows.remove(ev.xdestroywindow.window)
                scheduleWindowRefresh()
            }

        case XConst.propertyNotify:
            if ev.xproperty.window == canvas.root {
                if workspaceRootAtoms.contains(ev.xproperty.atom) {
                    scheduleWindowRefresh(workspaces: true)
                } else if clientListRootAtoms.contains(ev.xproperty.atom) {
                    scheduleWindowRefresh()
                }
            } else if ev.xproperty.window == cdeWmWindow,
                      cdeWorkspaceAtoms.contains(ev.xproperty.atom)
                        || cdeWorkspaceInfoAtoms.contains(ev.xproperty.atom) {
                scheduleWindowRefresh(workspaces: true)
            } else if observedClientWindows.contains(ev.xproperty.window),
                      clientStateAtoms.contains(ev.xproperty.atom) {
                scheduleWindowRefresh()
            }

        case XConst.buttonPress:
            onButtonPress(ev.xbutton)

        case XConst.buttonRelease:
            onButtonRelease(ev.xbutton)

        case XConst.motionNotify:
            if let p = popup, ev.xmotion.window == p.canvas.window {
                let idx = p.cells.firstIndex(where: { $0.contains(Int(ev.xmotion.x), Int(ev.xmotion.y)) })
                if idx != p.hover { popup?.hover = idx; drawPopup() }
            }

        default:
            break
        }
    }

    private func onButtonPress(_ e: XButtonEvent) {
        // Подпанелът държи грабване на показалеца: затваря се при клик извън него.
        if let p = popup {
            if e.window == p.canvas.window,
               let idx = p.cells.firstIndex(where: { $0.contains(Int(e.x), Int(e.y)) }) {
                runSubpanelItem(p.node.controls[idx])
                if config.panel.subpanelUnpost { closePopup() }
                return
            }
            let owner = p.owner
            closePopup()
            if e.window == canvas.window, let item = layout.item(at: Int(e.x), Int(e.y)), item.kind == owner {
                return // клик върху същата стрелка само затваря подпанела
            }
            if e.window != canvas.window { return }
        }

        guard e.window == canvas.window else { return }
        let item = layout.item(at: Int(e.x), Int(e.y))
        guard e.button == 1, let it = item else { return }
        switch it.kind {
        case .control, .switchControl, .subpanelArrow, .activeWindow, .taskPage,
             .fileManager, .textEditor, .startButton:
            pressed = it.kind
            needsRedraw = true
        default:
            break
        }
    }

    private func onButtonRelease(_ e: XButtonEvent) {
        guard e.window == canvas.window else { return }
        let was = pressed
        pressed = nil
        needsRedraw = true
        guard e.button == 1, let item = layout.item(at: Int(e.x), Int(e.y)) else { return }

        switch item.kind {
        case .activeWindow(let i):
            if was == item.kind, clients.indices.contains(i) {
                if clients[i].isActive && !clients[i].isMinimized {
                    _ = XIconifyWindow(canvas.display, clients[i].window, canvas.screen)
                    XFlush(canvas.display)
                } else {
                    canvas.activateWindow(clients[i].window)
                }
            }
        case .taskPage(let backward):
            if was == item.kind {
                let pageSize = max(1, layout.items.reduce(into: 0) { count, item in
                    if case .activeWindow = item.kind { count += 1 }
                })
                taskWindowOffset = max(0, min(
                    clients.count - pageSize,
                    taskWindowOffset + (backward ? -pageSize : pageSize)
                ))
                relayoutIfNeeded(force: true)
            }
        case .fileManager:
            if was == item.kind { launchFileManager(at: NSHomeDirectory()) }
        case .textEditor:
            if was == item.kind { launchTextEditor() }
        case .workspace(let i):
            if let wm = cdeWmWindow, i < cdeWorkspaces.count,
               let name = canvas.atomName(Atom(cdeWorkspaces[i])) {
                canvas.sendCdeWorkspaceRequest(to: wm, name: name)
            } else {
                canvas.sendRootMessage("_NET_CURRENT_DESKTOP", data: [i, 0])
            }
        case .subpanelArrow(let b, let i):
            if was == item.kind { openPopup(box: b, index: i, from: item) }
        case .control(let b, let i):
            if was == item.kind { activate(config.boxes[b].controls[i].control, kind: item.kind) }
        case .switchControl(let i):
            if was == item.kind, let sw = config.workspaceSwitch { activate(sw.controls[i], kind: item.kind) }
        case .startButton:
            if was == item.kind { toggleStartMenu(from: item) }
        case .handle:
            break
        case .sideFrame, .clock:
            break
        }
    }

    /// `single_click` – действие при първия клик; `double_click` – втори клик до 500 ms.
    private func activate(_ control: ControlSpec, kind: LayoutItem.Kind) {
        if config.panel.controlBehavior == .doubleClick {
            let now = Date()
            if let last = lastClick, last.kind == kind, now.timeIntervalSince(last.time) < 0.5 {
                lastClick = nil
            } else {
                lastClick = (kind, now)
                return
            }
        }
        runPush(control, key: animationKey(kind))
    }

    private func animationKey(_ kind: LayoutItem.Kind) -> String {
        switch kind {
        case .control(let b, let i): return "c\(b).\(i)"
        case .switchControl(let i): return "s\(i)"
        default: return "x"
        }
    }

    // MARK: - Действия

    private func runPush(_ c: ControlSpec, key: String?) {
        var action = c.pushAction
        if action == nil, c.type == .file, let f = c.fileName { action = PanelAction(name: "Open", arguments: [f]) }
        guard let a = action else { return }
        launch(a)
        busyUntil = Date().addingTimeInterval(3)
        if let key = key, let name = c.pushAnimation, let anim = config.animations[name], !anim.frames.isEmpty {
            animations[key] = (Date(), anim)
        }
        needsRedraw = true
    }

    private func runSubpanelItem(_ c: ControlSpec) { runPush(c, key: nil) }

    private func launch(_ a: PanelAction) {
        // Make directory opening use the Swift CDE file manager even when the
        // optional CDE action database is unavailable on this installation.
        if a.name == "Open", let path = a.arguments.first {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
               isDirectory.boolValue {
                launchFileManager(at: path)
                return
            }
        }
        if cdeWmWindow != nil {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            p.arguments = ["dtaction", a.name] + a.arguments
            p.standardInput = FileHandle.nullDevice
            do { try p.run() } catch {
                FileHandle.standardError.write(Data("dtpanel: неуспешно CDE действие '\(a.name)': \(error)\n".utf8))
            }
            return
        }
        var command = actions.shellCommand(for: a)
        // Без ACTION дефиниция „Open“ се предава на xdg-open (вместо DtDts).
        if a.name == "Open", actions.definitions["Open"] == nil {
            command = (["xdg-open"] + a.arguments.map(ActionRegistry.shellQuote)).joined(separator: " ")
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", command]
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch {
            FileHandle.standardError.write(Data("dtpanel: неуспешно стартиране на '\(command)': \(error)\n".utf8))
        }
    }

    private func launchFileManager(at path: String) {
        let process = Process()
        let environment = ProcessInfo.processInfo.environment
        let installedPath = environment["CDE_INSTALLATION_TOP"]
            .map { URL(fileURLWithPath: $0).appendingPathComponent("bin/dtfile").path }
        let executable = [installedPath, "/usr/dt/bin/dtfile"]
            .compactMap { $0 }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
        if let executable {
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = ["-dir", path]
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["dtfile", "-dir", path]
        }
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            FileHandle.standardError.write(
                Data("dtpanel: неуспешно стартиране на dtfile за \(path): \(error)\n".utf8)
            )
        }
    }

    private func launchTextEditor() {
        let process = Process()
        let environment = ProcessInfo.processInfo.environment
        let installedPath = environment["CDE_INSTALLATION_TOP"]
            .map { URL(fileURLWithPath: $0).appendingPathComponent("bin/dtpad").path }
        let executable = [installedPath, "/usr/dt/bin/dtpad"]
            .compactMap { $0 }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
        if let executable {
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = []
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["dtpad"]
        }
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            FileHandle.standardError.write(Data("dtpanel: неуспешно стартиране на dtpad: \(error)\n".utf8))
        }
    }

    private func launch(_ application: DesktopApplication) {
        guard let executable = application.command.first else { return }
        var command = application.command
        if application.runsInTerminal {
            command = ["x-terminal-emulator", "-e"] + command
        }

        let process = Process()
        if command[0].contains("/") {
            process.executableURL = URL(fileURLWithPath: command[0])
            process.arguments = Array(command.dropFirst())
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = command
        }
        if let directory = application.workingDirectory {
            process.currentDirectoryURL = URL(fileURLWithPath: directory, isDirectory: true)
        }
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            FileHandle.standardError.write(
                Data("dtpanel: неуспешно стартиране на '\(application.name)' (\(executable)): \(error)\n".utf8)
            )
        }
    }

    // MARK: - Подпанел

    private func openPopup(box: Int, index: Int, from item: LayoutItem) {
        guard let node = config.boxes[box].controls[index].subpanel, !node.controls.isEmpty,
              let pc = XCanvas(display: canvas.display) else { return }
        let geo = PanelLayout.subpanel(node, metrics: metrics)

        var rx: Int32 = 0, ry: Int32 = 0
        var child: Window = 0
        XTranslateCoordinates(canvas.display, canvas.window, canvas.root, 0, 0, &rx, &ry, &child)
        var x = Int(rx) + item.rect.x
        var y = Int(ry) - geo.height
        x = max(0, min(x, canvas.screenWidth - geo.width))
        if y < 0 { y = Int(ry) + windowHeight }

        let mask = XConst.buttonPressMask | XConst.buttonReleaseMask | XConst.pointerMotionMask
            | XConst.exposureMask | XConst.leaveWindowMask
        let win = pc.makeWindow(x: x, y: y, width: geo.width, height: geo.height,
                                overrideRedirect: true, eventMask: mask)
        pc.attach(window: win, width: geo.width, height: geo.height)
        XMapRaised(canvas.display, win)
        XGrabPointer(canvas.display, win, 1,
                     UInt32(XConst.buttonPressMask | XConst.buttonReleaseMask | XConst.pointerMotionMask),
                     XConst.grabModeAsync, XConst.grabModeAsync, 0, 0, 0)
        popup = Popup(canvas: pc, node: node, cells: geo.cells, titleHeight: geo.titleHeight,
                      owner: item.kind, hover: nil)
        drawPopup()
        needsRedraw = true
    }

    private func closePopup() {
        guard let p = popup else { return }
        XUngrabPointer(canvas.display, 0)
        XDestroyWindow(canvas.display, p.canvas.window)
        XFlush(canvas.display)
        p.canvas.close()
        popup = nil
        needsRedraw = true
    }

    private func toggleStartMenu(from item: LayoutItem) {
        if launchMenu != nil {
            closeStartMenu()
            return
        }
        closePopup()
        let model = LaunchMenuModel()
        let bin = LaunchMenuModel.desktopBinary
        let entries = model.standardEntries(
            applications: applicationGroups, workspace: nil, about: nil,
            lockScreen: .command([bin("dtaction"), "LockDisplay"]),
            logOut: .command([bin("dtaction"), "ExitSession"])
        )
        let menu = CascadeMenu(blitter: blitter, root: canvas.root, router: router, entries: entries,
                               banner: LaunchMenuModel.bannerTitle,
                               screenWidth: canvas.screenWidth, screenHeight: canvas.screenHeight)
        let icons = menuIcons
        menu.iconProvider = { key, size in icons.surface(for: key, size: size) }
        launchModel = model
        launchMenu = menu
        var rootX: Int32 = 0, rootY: Int32 = 0
        var child: Window = 0
        XTranslateCoordinates(canvas.display, canvas.window, canvas.root, 0, 0, &rootX, &rootY, &child)
        if !menu.open(x: Int(rootX) + item.rect.x, bottom: Int(rootY)) {
            FileHandle.standardError.write(Data("dtpanel: не мога да прихвана показалеца за Launch менюто\n".utf8))
        }
        preloadMenuIcons(entries)
        needsRedraw = true
    }

    /// Decodes the menu icons on worker threads; open levels repaint when
    /// they arrive through the mailbox.
    private func preloadMenuIcons(_ entries: [CascadeMenuEntry]) {
        let mailbox = mailbox
        menuIcons.preload(LaunchMenuModel.iconKeys(entries), sizes: [22, 20],
                          deliver: { work in mailbox.post(work) },
                          completion: { [weak self] in self?.launchMenu?.refreshIcons() })
    }

    private func closeStartMenu() {
        guard let menu = launchMenu else { return }
        menu.close()
        XFlush(canvas.display)
        launchMenu = nil
        launchModel = nil
        needsRedraw = true
    }

    private func isMenuWindow(_ window: Window) -> Bool {
        window == canvas.window || window == popup?.canvas.window || launchMenu?.owns(window) == true
    }

    /// Input while the Launch menu holds the grab; false lets the event through.
    private func handleLaunchMenuEvent(_ ev: inout XEvent) -> Bool {
        guard let menu = launchMenu else { return false }
        let outcome: CascadeMenu.Outcome
        switch ev.type {
        case XConst.motionNotify:
            menu.pointerMoved(rootX: Int(ev.xmotion.x_root), rootY: Int(ev.xmotion.y_root))
            return true
        case XConst.buttonPress:
            outcome = menu.buttonPressed(rootX: Int(ev.xbutton.x_root), rootY: Int(ev.xbutton.y_root))
        case XConst.buttonRelease:
            outcome = menu.buttonReleased(rootX: Int(ev.xbutton.x_root), rootY: Int(ev.xbutton.y_root))
        case XConst.keyPress:
            let keysym = XKeycodeToKeysym(canvas.display, KeyCode(truncatingIfNeeded: ev.xkey.keycode), 0)
            let key: CascadeMenu.Key
            switch keysym {
            case XStringToKeysym("Up"): key = .up
            case XStringToKeysym("Down"): key = .down
            case XStringToKeysym("Left"): key = .left
            case XStringToKeysym("Right"): key = .right
            case XStringToKeysym("Return"), XStringToKeysym("KP_Enter"), XStringToKeysym("space"): key = .activate
            case XStringToKeysym("Escape"): key = .escape
            default: return true
            }
            outcome = menu.key(key)
        default:
            return false
        }
        switch outcome {
        case .none:
            break
        case .close:
            closeStartMenu()
        case .activate(let entry):
            let action = launchModel?.action(for: entry)
            closeStartMenu()
            switch action {
            case .application(let application):
                launch(application)
            case .command(let command):
                if let error = DesktopLauncher.run(command) {
                    FileHandle.standardError.write(
                        Data("dtpanel: неуспешно стартиране на \(command.joined(separator: " ")): \(error)\n".utf8))
                }
            case .custom, .none:
                break
            }
        }
        return true
    }

    private func drawPopup() {
        guard let p = popup else { return }
        let c = p.canvas
        let bg = Palette.background
        c.fill(Rect(x: 0, y: 0, width: c.width, height: c.height), bg)
        if let title = p.node.spec.title, p.titleHeight > 0 {
            c.fill(Rect(x: 0, y: 0, width: c.width, height: p.titleHeight), bg.darker)
            c.centeredText(title, in: Rect(x: 0, y: 0, width: c.width, height: p.titleHeight), RGB(0xFFFFFF))
        }
        for (i, cell) in p.cells.enumerated() {
            let ctrl = p.node.controls[i]
            c.bevel(cell, base: bg, raised: p.hover != i, thickness: 1)
            let iconRect = Rect(x: cell.x + (cell.width - metrics.iconSize) / 2, y: cell.y + metrics.padding,
                                width: metrics.iconSize, height: metrics.iconSize)
            drawIcon(named: ctrl.icon, in: iconRect, on: c, fallbackLabel: ctrl.label ?? ctrl.name)
            if let label = ctrl.label {
                c.centeredText(label, in: Rect(x: cell.x, y: cell.maxY - 16, width: cell.width, height: 14), Palette.text)
            }
        }
        c.bevel(Rect(x: 0, y: 0, width: c.width, height: c.height), base: bg, raised: true)
        c.present()
    }

    // MARK: - Рисуване

    private func image(named name: String, size: Int? = nil) -> RGBAImage? {
        let targetSize = size ?? metrics.iconSize
        let key = "\(name)|\(targetSize)"
        if let cached = iconCache[key] { return cached }
        let resolution: PanelResolution
        switch targetSize {
        case 48...: resolution = .high
        case 28...: resolution = .medium
        default: resolution = .low
        }
        let img = locator.load(name, resolution: resolution)?.resized(toFit: targetSize)
        iconCache[key] = img
        return img
    }

    private func drawIcon(named name: String?, in r: Rect, on c: XCanvas, fallbackLabel: String,
                          imageSize: Int? = nil) {
        if let name = name, let img = image(named: name, size: imageSize) {
            c.draw(img, at: r.x + (r.width - img.width) / 2, r.y + (r.height - img.height) / 2,
                   over: Palette.background)
        } else {
            // липсваща икона: вдлъбната кутия с първата буква
            c.fill(r, Palette.background.darker.scaled(1.4))
            c.bevel(r, base: Palette.background, raised: false, thickness: 1)
            c.centeredText(String(fallbackLabel.prefix(1)).uppercased(), in: r, Palette.text)
        }
    }

    private func redraw() {
        needsRedraw = false
        let snap = state.snapshot()
        let bg = Palette.background
        let full = Rect(x: 0, y: 0, width: windowWidth, height: windowHeight)
        canvas.verticalGradient(full, top: Palette.barTop, middle: bg, bottom: Palette.barBottom)
        canvas.line(0, 0, windowWidth - 1, 0, RGB(JDSTheme.panelTextLight))

        for item in layout.items { draw(item, snap) }

        if options.stats, statusHeight > 0 {
            let strip = Rect(x: 0, y: layout.height, width: windowWidth, height: statusHeight)
            canvas.fill(strip, bg.darker.scaled(1.3))
            canvas.text(snap.stats.summary, x: 6, baseline: strip.y + statusHeight - 3, Palette.text)
        }
        canvas.bevel(full, base: bg, raised: true)
        canvas.present()
    }

    private func draw(_ item: LayoutItem, _ snap: PanelState.Snapshot) {
        let bg = Palette.background
        let r = item.rect
        switch item.kind {
        case .handle:
            canvas.bevel(r, base: bg, raised: true, thickness: 1)
            let cx = r.x + r.width / 2
            for dx in [-3, 0, 3] {
                canvas.line(cx + dx, r.y + 6, cx + dx, r.maxY - 7, bg.darker)
                canvas.line(cx + dx + 1, r.y + 6, cx + dx + 1, r.maxY - 7, bg.lighter)
            }

        case .sideFrame:
            canvas.fill(r, RGB(0x28313D))

        case .startButton:
            // Shared with dtwm's front panel: orange button, S-curved right edge.
            let isPressed = pressed == item.kind || launchMenu != nil
            canvas.withCairo { context in
                PanelControls.launchButton(context, PixelRect(x: r.x, y: r.y, width: r.width, height: r.height),
                                           label: "Launch", pressed: isPressed)
            }

        case .fileManager, .textEditor:
            canvas.fill(r, bg)
            canvas.bevel(r, base: bg, raised: pressed != item.kind, thickness: 1)
            let iconName = item.kind == .fileManager ? "Fphome" : "Dtpenpd"
            let label = item.kind == .fileManager ? "File Manager" : "Text Editor"
            let iconSize = min(42, min(r.width - 2, r.height - 2))
            let iconRect = Rect(x: r.x + (r.width - iconSize) / 2,
                                y: r.y + (r.height - iconSize) / 2,
                                width: iconSize, height: iconSize)
            drawIcon(named: iconName, in: iconRect, on: canvas,
                     fallbackLabel: label, imageSize: iconSize)

        case .activeWindow(let index):
            guard clients.indices.contains(index) else { return }
            canvas.verticalGradient(r, top: clients[index].isActive ? Palette.taskActiveTop : Palette.taskTop,
                                    bottom: clients[index].isActive ? Palette.taskActiveBottom : Palette.taskBottom)
            canvas.bevel(r, base: clients[index].isActive ? Palette.taskActiveTop : Palette.taskTop,
                         raised: !clients[index].isActive && pressed != item.kind, thickness: 1)
            let title = clients[index].title
            let maxWidth = max(r.width - 12, 0)
            var fitted = title
            while !fitted.isEmpty && canvas.textWidth(fitted) > maxWidth {
                fitted.removeLast()
            }
            if fitted != title, !fitted.isEmpty {
                while !fitted.isEmpty && canvas.textWidth(fitted + "...") > maxWidth {
                    fitted.removeLast()
                }
                fitted += "..."
            }
            if clients[index].isActive {
                canvas.line(r.x + 1, r.y + 1, r.maxX - 2, r.y + 1, RGB(JDSTheme.taskActiveBottom))
                canvas.line(r.x + 1, r.y + 1, r.x + 1, r.maxY - 2, RGB(JDSTheme.taskActiveBottom))
                canvas.line(r.x + 1, r.maxY - 2, r.maxX - 2, r.maxY - 2, RGB(JDSTheme.panelTextLight))
                canvas.line(r.maxX - 2, r.y + 1, r.maxX - 2, r.maxY - 2, RGB(JDSTheme.panelTextLight))
            }
            canvas.centeredText(fitted, in: r, clients[index].isActive
                                 ? RGB(JDSTheme.panelTextLight) : Palette.text)

        case .taskPage(let backward):
            canvas.bevel(r, base: bg, raised: pressed != item.kind, thickness: 1)
            let cx = r.x + r.width / 2
            let cy = r.y + r.height / 2
            let points = backward
                ? [(cx + 3, cy - 5), (cx + 3, cy + 5), (cx - 3, cy)]
                : [(cx - 3, cy - 5), (cx - 3, cy + 5), (cx + 3, cy)]
            canvas.triangle(points, Palette.text)

        case .clock:
            drawLCDClock(r, snap.now)

        case .subpanelArrow:
            let isOpen = popup?.owner == item.kind
            canvas.bevel(r, base: bg, raised: !isOpen, thickness: 1)
            let cx = r.x + r.width / 2, cy = r.y + r.height / 2
            canvas.triangle([(cx - 6, cy + 3), (cx + 6, cy + 3), (cx, cy - 4)], Palette.text)

        case .workspace(let i):
            let active = i == currentWorkspace
            let base = active ? Palette.activeWorkspace : RGB(JDSTheme.workspaceInactive)
            canvas.fill(r, base)
            canvas.bevel(r, base: base, raised: !active, thickness: 2)
            let name = i < workspaceNames.count ? workspaceNames[i] : "\(i + 1)"
            let label = r.width < 40 || canvas.textWidth(name) > r.width - 4 ? "\(i + 1)" : name
            canvas.centeredText(label, in: r, active ? RGB(0xFFFFFF) : Palette.text)

        case .control(let b, let i):
            drawControl(config.boxes[b].controls[i].control, rect: r, pressed: pressed == item.kind,
                        key: animationKey(item.kind), snap)

        case .switchControl(let i):
            if let sw = config.workspaceSwitch {
                drawControl(sw.controls[i], rect: r, pressed: pressed == item.kind,
                            key: animationKey(item.kind), snap)
            }
        }
    }

    private func drawControl(_ c: ControlSpec, rect r: Rect, pressed isPressed: Bool, key: String,
                             _ snap: PanelState.Snapshot) {
        let bg = Palette.background
        canvas.fill(r, bg)
        if c.type == .blank { return }
        canvas.bevel(r, base: bg, raised: !isPressed, thickness: 2)

        let off = isPressed ? 1 : 0
        let iconRect = Rect(
            x: r.x + max(0, (r.width - metrics.iconSize) / 2) + off,
            y: r.y + max(0, (r.height - metrics.iconSize) / 2) + off,
            width: min(metrics.iconSize, r.width), height: min(metrics.iconSize, r.height)
        )

        switch c.type {
        case .clock:
            drawClock(iconRect, snap.now)
        case .date:
            drawDate(iconRect, snap.now, format: c.dateFormat)
        case .busy:
            let busy = Date() < busyUntil
            let d = metrics.iconSize / 2
            let light = Rect(x: iconRect.x + (iconRect.width - d) / 2, y: iconRect.y + (iconRect.height - d) / 2,
                             width: d, height: d)
            canvas.ellipse(light, fill: true, busy ? Palette.busyActive : Palette.busyIdle)
            canvas.ellipse(light, fill: false, bg.darker)
        case .icon, .file, .client, .blank:
            var name = c.icon
            if c.monitorType != .none, snap.monitors[monitorKey(c)]?.hasContent == true,
               let alt = c.alternateIcon {
                name = alt
            }
            if let a = animations[key] {
                let elapsed = Int(Date().timeIntervalSince(a.start) * 1000)
                var t = 0
                var frame: String?
                for f in a.animation.frames {
                    t += max(f.delayMs, 40)
                    if elapsed < t { frame = f.image; break }
                }
                if let frame = frame { name = frame } else { animations[key] = nil }
            }
            drawIcon(named: name, in: iconRect, on: canvas, fallbackLabel: c.label ?? c.name)
            if c.monitorType == .mail, snap.monitors[monitorKey(c)]?.hasContent == true, c.alternateIcon == nil {
                let dot = Rect(x: iconRect.maxX - 10, y: iconRect.y, width: 9, height: 9)
                canvas.ellipse(dot, fill: true, Palette.mailAlert)
            }
        }

        if metrics.labelHeight > 0, let label = c.label {
            canvas.centeredText(label, in: Rect(x: r.x, y: r.maxY - metrics.labelHeight - 3,
                                                width: r.width, height: metrics.labelHeight), Palette.text)
        }
    }

    private func drawClock(_ r: Rect, _ now: Date) {
        let face = Rect(x: r.x + 3, y: r.y + 3, width: r.width - 6, height: r.height - 6)
        canvas.ellipse(face, fill: true, Palette.clockFace)
        canvas.ellipse(face, fill: false, Palette.text)
        let cx = Double(face.x) + Double(face.width) / 2, cy = Double(face.y) + Double(face.height) / 2
        let radius = Double(face.width) / 2 - 2
        for h in 0..<12 {
            let a = Double(h) * 30 * Double.pi / 180
            let inner = radius * (h % 3 == 0 ? 0.78 : 0.88)
            canvas.line(Int(cx + inner * sin(a)), Int(cy - inner * cos(a)),
                        Int(cx + radius * sin(a)), Int(cy - radius * cos(a)), Palette.text)
        }
        let angles = DateFormatting.clockAngles(now)
        func hand(_ deg: Double, _ len: Double, width: Int) {
            let a = deg * Double.pi / 180
            let x2 = Int(cx + len * sin(a)), y2 = Int(cy - len * cos(a))
            for d in 0..<width { canvas.line(Int(cx) + d, Int(cy), x2 + d, y2, Palette.text) }
        }
        hand(angles.hour, radius * 0.5, width: 2)
        hand(angles.minute, radius * 0.8, width: 1)
    }

    /// Two-line clock shared with dtwm: LCD time above weekday, date, year.
    private func drawLCDClock(_ r: Rect, _ now: Date) {
        let face = Rect(x: r.x + 3, y: 3, width: max(1, r.width - 6), height: r.height - 6)
        canvas.verticalGradient(face, top: RGB(0xF0F1F2), bottom: RGB(0xC5C8CB))
        canvas.bevel(face, base: RGB(0xA6A9A5), raised: true, thickness: 1)
        let time = clockFormatter.string(from: now)
        let date = dateFormatter.string(from: now)
        canvas.withCairo { context in
            PanelControls.lcdClock(context, PixelRect(x: face.x, y: face.y, width: face.width,
                                                      height: face.height), time: time, date: date)
        }
    }

    private func drawDate(_ r: Rect, _ now: Date, format: String?) {
        let box = Rect(x: r.x + 2, y: r.y + 2, width: r.width - 4, height: r.height - 4)
        canvas.fill(box, Palette.clockFace)
        canvas.bevel(box, base: Palette.background, raised: false, thickness: 1)
        let lines = DateFormatting.format(now, format).components(separatedBy: "\n")
        let lh = canvas.fontHeight + 2
        var y = box.y + (box.height - lh * lines.count) / 2
        for line in lines {
            canvas.centeredText(line, in: Rect(x: box.x, y: y, width: box.width, height: lh), Palette.text)
            y += lh
        }
    }
}
