import DtPanelX11
import DtPanelCore
import Foundation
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

private struct StartMenuPopup {
    var canvas: XCanvas
    var origin: Rect
    var categoryRows: [Rect]
    var firstCategory = 0
    var maxVisibleCategories = 0
    var submenuCanvas: XCanvas?
    var submenuOrigin: Rect?
    var applicationRows: [Rect] = []
    var selectedCategory: Int?
    var hoveredApplication: Int?
    var firstApplication = 0
    var maxVisibleApplications = 0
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
    private let menuHeaderHeight = 26
    private let menuRowHeight = 24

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
    private var startMenu: StartMenuPopup?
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
            flushPendingWindowRefresh()
            if state.takeDirty() { needsRedraw = true }
            if needsRedraw { redraw() }
            if let limit = options.screenshotAfter, Date().timeIntervalSince(started) > limit { running = false }

            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let timeout = XPending(canvas.display) > 0 ? 0 : (animations.isEmpty ? 200 : 40)
            _ = poll(&pfd, 1, Int32(timeout))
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
        switch ev.type {
        case XConst.expose:
            if ev.xexpose.window == canvas.window { if ev.xexpose.count == 0 { canvas.present() } }
            else if let p = popup, ev.xexpose.window == p.canvas.window { drawPopup(); }
            else if let menu = startMenu, ev.xexpose.window == menu.canvas.window { drawStartMenu() }
            else if let menu = startMenu, ev.xexpose.window == menu.submenuCanvas?.window { drawStartSubmenu() }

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
            if startMenu != nil {
                updateStartMenuPointer(x: Int(ev.xmotion.x_root), y: Int(ev.xmotion.y_root))
            } else if let p = popup, ev.xmotion.window == p.canvas.window {
                let idx = p.cells.firstIndex(where: { $0.contains(Int(ev.xmotion.x), Int(ev.xmotion.y)) })
                if idx != p.hover { popup?.hover = idx; drawPopup() }
            }

        default:
            break
        }
    }

    private func onButtonPress(_ e: XButtonEvent) {
        if startMenu != nil {
            handleStartMenuButtonPress(e)
            return
        }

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
        if startMenu != nil {
            closeStartMenu()
            return
        }
        closePopup()
        guard let menuCanvas = XCanvas(display: canvas.display) else { return }

        var rootX: Int32 = 0, rootY: Int32 = 0
        var child: Window = 0
        XTranslateCoordinates(canvas.display, canvas.window, canvas.root, 0, 0, &rootX, &rootY, &child)
        let width = 220
        let panelTop = Int(rootY)
        let categoryCount = max(applicationGroups.count, 1)
        let desiredHeight = menuHeaderHeight + categoryCount * menuRowHeight + 8
        let height = min(desiredHeight, max(panelTop - 8, menuHeaderHeight + menuRowHeight + 8))
        let visible = max(1, (height - menuHeaderHeight - 8) / menuRowHeight)
        let rowCount = min(applicationGroups.count, visible)
        let rows = (0..<rowCount).map {
            Rect(x: 4, y: menuHeaderHeight + 4 + $0 * menuRowHeight,
                 width: width - 8, height: menuRowHeight)
        }
        let x = max(0, min(Int(rootX) + item.rect.x, canvas.screenWidth - width))
        let y = max(0, panelTop - height)
        let origin = Rect(x: x, y: y, width: width, height: height)
        let mask = XConst.buttonPressMask | XConst.pointerMotionMask | XConst.exposureMask
        let window = menuCanvas.makeWindow(x: x, y: y, width: width, height: height,
                                           overrideRedirect: true, eventMask: mask)
        menuCanvas.attach(window: window, width: width, height: height)
        startMenu = StartMenuPopup(canvas: menuCanvas, origin: origin, categoryRows: rows,
                                   maxVisibleCategories: visible)
        XMapRaised(canvas.display, window)
        let grabResult = XGrabPointer(
            canvas.display, window, 0,
            UInt32(XConst.buttonPressMask | XConst.pointerMotionMask),
            XConst.grabModeAsync, XConst.grabModeAsync, 0, 0, 0
        )
        guard grabResult == 0 else {
            closeStartMenu()
            FileHandle.standardError.write(Data("dtpanel: не мога да прихвана показалеца за Start менюто\n".utf8))
            return
        }
        drawStartMenu()
    }

    private func closeStartMenu() {
        guard let menu = startMenu else { return }
        XUngrabPointer(canvas.display, 0)
        if let submenu = menu.submenuCanvas {
            XDestroyWindow(canvas.display, submenu.window)
            submenu.close()
        }
        XDestroyWindow(canvas.display, menu.canvas.window)
        XFlush(canvas.display)
        menu.canvas.close()
        startMenu = nil
        needsRedraw = true
    }

    private func closeStartSubmenu() {
        guard let submenu = startMenu?.submenuCanvas else { return }
        XDestroyWindow(canvas.display, submenu.window)
        submenu.close()
        startMenu?.submenuCanvas = nil
        startMenu?.submenuOrigin = nil
        startMenu?.applicationRows = []
        startMenu?.selectedCategory = nil
        startMenu?.hoveredApplication = nil
        XFlush(canvas.display)
    }

    private func isMenuWindow(_ window: Window) -> Bool {
        window == canvas.window || window == popup?.canvas.window
            || window == startMenu?.canvas.window || window == startMenu?.submenuCanvas?.window
    }

    private func updateStartMenuPointer(x: Int, y: Int) {
        guard let menu = startMenu else { return }
        let localX = x - menu.origin.x
        let localY = y - menu.origin.y
        if menu.origin.contains(x, y) {
            if let row = menu.categoryRows.firstIndex(where: { $0.contains(localX, localY) }) {
                let category = menu.firstCategory + row
                if applicationGroups.indices.contains(category), menu.selectedCategory != category {
                    showStartSubmenu(category)
                }
            } else if menu.selectedCategory != nil {
                closeStartSubmenu()
                drawStartMenu()
            }
            return
        }

        if let origin = menu.submenuOrigin, origin.contains(x, y),
           let row = menu.applicationRows.firstIndex(where: { $0.contains(x - origin.x, y - origin.y) }) {
            let application = menu.firstApplication + row
            if menu.hoveredApplication != application {
                startMenu?.hoveredApplication = application
                drawStartSubmenu()
            }
        }
    }

    private func handleStartMenuButtonPress(_ event: XButtonEvent) {
        let x = Int(event.x_root), y = Int(event.y_root)
        if event.button == 4 || event.button == 5 {
            scrollStartMenu(x: x, y: y, delta: event.button == 4 ? -1 : 1)
            return
        }
        guard event.button == 1, let menu = startMenu else {
            closeStartMenu()
            return
        }

        if let origin = menu.submenuOrigin, origin.contains(x, y),
           let row = menu.applicationRows.firstIndex(where: { $0.contains(x - origin.x, y - origin.y) }) {
            let index = menu.firstApplication + row
            if let category = menu.selectedCategory,
               applicationGroups.indices.contains(category),
               applicationGroups[category].applications.indices.contains(index) {
                let application = applicationGroups[category].applications[index]
                closeStartMenu()
                launch(application)
            }
            return
        }

        if menu.origin.contains(x, y),
           let row = menu.categoryRows.firstIndex(where: { $0.contains(x - menu.origin.x, y - menu.origin.y) }) {
            let category = menu.firstCategory + row
            if applicationGroups.indices.contains(category) { showStartSubmenu(category) }
            return
        }
        closeStartMenu()
    }

    private func scrollStartMenu(x: Int, y: Int, delta: Int) {
        guard let menu = startMenu else { return }
        if let origin = menu.submenuOrigin, origin.contains(x, y),
           let category = menu.selectedCategory {
            let count = applicationGroups[category].applications.count
            let offset = max(0, min(menu.firstApplication + delta, count - menu.maxVisibleApplications))
            guard offset != menu.firstApplication else { return }
            startMenu?.firstApplication = offset
            startMenu?.hoveredApplication = nil
            rebuildApplicationRows()
            drawStartSubmenu()
            return
        }
        guard menu.origin.contains(x, y) else { return }
        let offset = max(0, min(menu.firstCategory + delta,
                                applicationGroups.count - menu.maxVisibleCategories))
        guard offset != menu.firstCategory else { return }
        closeStartSubmenu()
        startMenu?.firstCategory = offset
        rebuildCategoryRows()
        drawStartMenu()
    }

    private func rebuildCategoryRows() {
        guard let menu = startMenu else { return }
        let count = min(menu.maxVisibleCategories, applicationGroups.count - menu.firstCategory)
        startMenu?.categoryRows = (0..<max(count, 0)).map {
            Rect(x: 4, y: menuHeaderHeight + 4 + $0 * menuRowHeight,
                 width: menu.origin.width - 8, height: menuRowHeight)
        }
    }

    private func rebuildApplicationRows() {
        guard let menu = startMenu, let category = menu.selectedCategory,
              applicationGroups.indices.contains(category) else { return }
        let count = min(menu.maxVisibleApplications,
                        applicationGroups[category].applications.count - menu.firstApplication)
        startMenu?.applicationRows = (0..<max(count, 0)).map {
            Rect(x: 4, y: menuHeaderHeight + 4 + $0 * menuRowHeight,
                 width: max((menu.submenuOrigin?.width ?? 8) - 8, 0), height: menuRowHeight)
        }
    }

    private func showStartSubmenu(_ category: Int) {
        guard applicationGroups.indices.contains(category), let menu = startMenu else { return }
        let rowIndex = category - menu.firstCategory
        guard menu.categoryRows.indices.contains(rowIndex) else { return }
        let row = menu.categoryRows[rowIndex]
        if menu.selectedCategory == category { return }
        closeStartSubmenu()
        guard let submenuCanvas = XCanvas(display: canvas.display) else { return }

        let group = applicationGroups[category]
        let longestName = group.applications.map { menu.canvas.textWidth($0.name) }.max() ?? 120
        let width = min(360, max(220, longestName + 52))
        let panelTop = canvas.screenHeight - windowHeight
        let desiredHeight = menuHeaderHeight + group.applications.count * menuRowHeight + 8
        let height = min(desiredHeight, max(panelTop - 8, menuHeaderHeight + menuRowHeight + 8))
        let visible = max(1, (height - menuHeaderHeight - 8) / menuRowHeight)
        let rowCount = min(group.applications.count, visible)
        let rightX = menu.origin.maxX - 3
        let x = rightX + width <= canvas.screenWidth
            ? rightX : max(menu.origin.x - width + 3, 0)
        let desiredY = menu.origin.y + row.y
        let y = max(0, min(desiredY, panelTop - height))
        let origin = Rect(x: x, y: y, width: width, height: height)
        let window = submenuCanvas.makeWindow(x: x, y: y, width: width, height: height,
                                              overrideRedirect: true,
                                              eventMask: XConst.exposureMask)
        submenuCanvas.attach(window: window, width: width, height: height)

        startMenu?.selectedCategory = category
        startMenu?.hoveredApplication = nil
        startMenu?.firstApplication = 0
        startMenu?.maxVisibleApplications = visible
        startMenu?.submenuCanvas = submenuCanvas
        startMenu?.submenuOrigin = origin
        startMenu?.applicationRows = (0..<rowCount).map {
            Rect(x: 4, y: menuHeaderHeight + 4 + $0 * menuRowHeight,
                 width: width - 8, height: menuRowHeight)
        }
        XMapRaised(canvas.display, window)
        drawStartMenu()
        drawStartSubmenu()
    }

    private func drawStartMenu() {
        guard let menu = startMenu else { return }
        let c = menu.canvas
        let bg = Palette.background
        let full = Rect(x: 0, y: 0, width: menu.origin.width, height: menu.origin.height)
        c.fill(full, bg)
        let header = Rect(x: 2, y: 2, width: full.width - 4, height: menuHeaderHeight)
        c.fill(header, bg.darker)
        c.centeredText("Applications", in: header, RGB(0xFFFFFF))

        if applicationGroups.isEmpty {
            c.centeredText("No applications found",
                           in: Rect(x: 4, y: menuHeaderHeight + 4, width: full.width - 8,
                                    height: menuRowHeight), Palette.text)
        }
        for (rowIndex, row) in menu.categoryRows.enumerated() {
            let index = menu.firstCategory + rowIndex
            guard applicationGroups.indices.contains(index) else { continue }
            let selected = menu.selectedCategory == index
            c.fill(row, selected ? Palette.activeWorkspace : bg)
            c.bevel(row, base: selected ? Palette.activeWorkspace : bg, raised: !selected, thickness: 1)
            let badge = Rect(x: row.x + 4, y: row.y + 4, width: 16, height: 16)
            drawCategoryIcon(applicationGroups[index].category, in: badge, on: c)
            let labelRect = Rect(x: row.x + 26, y: row.y, width: row.width - 48, height: row.height)
            c.centeredText(fittedMenuText(applicationGroups[index].category.rawValue,
                                          width: labelRect.width, canvas: c), in: labelRect, Palette.text)
            let cx = row.maxX - 10, cy = row.y + row.height / 2
            c.triangle([(cx - 3, cy - 5), (cx - 3, cy + 5), (cx + 3, cy)], Palette.text)
        }
        c.bevel(full, base: bg, raised: true)
        c.present()
    }

    private func drawStartSubmenu() {
        guard let menu = startMenu, let c = menu.submenuCanvas,
              let origin = menu.submenuOrigin, let category = menu.selectedCategory,
              applicationGroups.indices.contains(category) else { return }
        let bg = Palette.background
        let full = Rect(x: 0, y: 0, width: origin.width, height: origin.height)
        c.fill(full, bg)
        let header = Rect(x: 2, y: 2, width: full.width - 4, height: menuHeaderHeight)
        c.fill(header, bg.darker)
        c.centeredText(applicationGroups[category].category.rawValue, in: header, RGB(0xFFFFFF))

        for (rowIndex, row) in menu.applicationRows.enumerated() {
            let index = menu.firstApplication + rowIndex
            let applications = applicationGroups[category].applications
            guard applications.indices.contains(index) else { continue }
            let highlighted = menu.hoveredApplication == index
            c.fill(row, highlighted ? Palette.activeWorkspace : bg)
            c.bevel(row, base: highlighted ? Palette.activeWorkspace : bg,
                    raised: !highlighted, thickness: 1)
            let badge = Rect(x: row.x + 4, y: row.y + 4, width: 16, height: 16)
            drawDesktopApplicationIcon(applications[index], in: badge, on: c)
            let labelRect = Rect(x: row.x + 26, y: row.y, width: row.width - 32, height: row.height)
            c.centeredText(fittedMenuText(applications[index].name, width: labelRect.width, canvas: c),
                           in: labelRect, Palette.text)
        }
        c.bevel(full, base: bg, raised: true)
        c.present()
    }

    private func drawMenuBadge(_ label: String, in rect: Rect, on c: XCanvas) {
        c.fill(rect, Palette.activeWorkspace)
        c.bevel(rect, base: Palette.activeWorkspace, raised: true, thickness: 1)
        c.centeredText(label, in: rect, RGB(0xFFFFFF))
    }

    private func drawDesktopApplicationIcon(_ application: DesktopApplication, in rect: Rect, on c: XCanvas) {
        if let name = application.icon,
           let image = locator.load(name, resolution: .low)?.fitted(into: rect.width) {
            c.draw(image, at: rect.x + (rect.width - image.width) / 2,
                   rect.y + (rect.height - image.height) / 2, over: Palette.background)
        } else {
            drawMenuBadge(String(application.name.prefix(1)), in: rect, on: c)
        }
    }

    private func drawCategoryIcon(_ category: DesktopApplicationCategory, in rect: Rect, on c: XCanvas) {
        let name: String
        switch category {
        case .accessories: name = "applications-utilities"
        case .games: name = "applications-games"
        case .graphics: name = "applications-graphics"
        case .internet: name = "applications-internet"
        case .multimedia: name = "applications-multimedia"
        case .office: name = "x-office-document"
        case .programming: name = "applications-engineering"
        case .systemTools: name = "applications-system"
        case .education: name = "applications-education"
        case .science: name = "applications-science"
        case .settings: name = "preferences-system"
        case .other: name = "applications-utilities"
        }
        if let icon = image(named: name, size: rect.width)?.fitted(into: rect.width) {
            c.draw(icon, at: rect.x + (rect.width - icon.width) / 2,
                   rect.y + (rect.height - icon.height) / 2, over: Palette.background)
        } else {
            drawMenuBadge(String(category.rawValue.prefix(1)), in: rect, on: c)
        }
    }

    private func fittedMenuText(_ value: String, width: Int, canvas c: XCanvas) -> String {
        guard width > 0 else { return "" }
        var text = value
        while !text.isEmpty && c.textWidth(text) > width { text.removeLast() }
        if text != value {
            while !text.isEmpty && c.textWidth(text + "...") > width { text.removeLast() }
            text += "..."
        }
        return text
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
            // Силуетът повтаря CDE Launch: плосък ляв ръб и извито дясно рамо.
            let curve = min(10, max(5, r.height / 3))
            let points: [(Int, Int)] = [
                (r.x + 1, r.y + 2), (r.maxX - curve, r.y + 2),
                (r.maxX - curve / 2, r.y + 4), (r.maxX - 2, r.y + curve),
                (r.maxX - 2, r.maxY - curve), (r.maxX - curve / 2, r.maxY - 4),
                (r.maxX - curve, r.maxY - 2), (r.x + 1, r.maxY - 2)
            ]
            let launchColor = pressed == item.kind ? RGB(JDSTheme.launchPressed) : Palette.launch
            canvas.polygon(points, launchColor)
            canvas.verticalGradient(Rect(x: r.x + 2, y: r.y + 3, width: max(1, r.width - curve - 2), height: max(1, r.height - 6)),
                                   top: pressed == item.kind ? RGB(JDSTheme.launchPressed) : RGB(JDSTheme.launchTop),
                                   bottom: pressed == item.kind ? RGB(JDSTheme.launchPressed) : RGB(JDSTheme.launchBottom))
            canvas.line(r.x + 1, r.y + 2, r.maxX - curve, r.y + 2, Palette.launch.lighter)
            canvas.line(r.x + 1, r.y + 2, r.x + 1, r.maxY - 2, Palette.launch.lighter)
            canvas.line(r.x + 1, r.maxY - 2, r.maxX - curve, r.maxY - 2, Palette.launch.darker)
            canvas.line(r.maxX - curve / 2, r.y + 4, r.maxX - 2, r.y + curve, Palette.launch.lighter)
            canvas.line(r.maxX - 2, r.y + curve, r.maxX - 2, r.maxY - curve, Palette.launch.darker)
            canvas.line(r.maxX - 2, r.maxY - curve, r.maxX - curve / 2, r.maxY - 4, Palette.launch.darker)
            let baseline = r.y + (r.height + canvas.fontHeight) / 2 - 2
            let labelWidth = canvas.textWidth("Launch")
            let lx = r.x + max(20, (r.width - labelWidth) / 2)
            canvas.text("Launch", x: lx + 1, baseline: baseline + 1, RGB(0x17440C))
            canvas.text("Launch", x: lx, baseline: baseline, RGB(0xFFFFFF))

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

    private func drawLCDClock(_ r: Rect, _ now: Date) {
        let face = Rect(x: r.x + 3, y: 1, width: max(1, r.width - 6), height: r.height - 2)
        canvas.fill(face, Palette.background)
        canvas.bevel(face, base: RGB(0xA6A9A5), raised: false, thickness: 1)

        let value = DateFormatting.format(now, "%H:%M")
        let digitWidth = 14
        let colonWidth = 6
        let textWidth = value.reduce(0) { $0 + ($1 == ":" ? colonWidth : digitWidth) + 1 } - 1
        var x = face.x + max(2, (face.width - textWidth) / 2)
        let y = face.y + 1
        let masks: [Character: UInt8] = [
            "0": 0b0111111, "1": 0b0000110, "2": 0b1011011, "3": 0b1001111,
            "4": 0b1100110, "5": 0b1101101, "6": 0b1111101, "7": 0b0000111,
            "8": 0b1111111, "9": 0b1101111,
        ]

        for character in value {
            if character == ":" {
                let dot = RGB(JDSTheme.clockSegment)
                canvas.fill(Rect(x: x + 2, y: y + 6, width: 2, height: 3), dot)
                canvas.fill(Rect(x: x + 2, y: y + 14, width: 2, height: 3), dot)
                x += colonWidth + 1
                continue
            }

            let mask = masks[character] ?? 0
            let segments: [(UInt8, Rect)] = [
                (0b0000001, Rect(x: x + 2, y: y, width: 10, height: 2)),
                (0b0000010, Rect(x: x + 11, y: y + 2, width: 2, height: 8)),
                (0b0000100, Rect(x: x + 11, y: y + 12, width: 2, height: 8)),
                (0b0001000, Rect(x: x + 2, y: y + 20, width: 10, height: 2)),
                (0b0010000, Rect(x: x, y: y + 12, width: 2, height: 8)),
                (0b0100000, Rect(x: x, y: y + 2, width: 2, height: 8)),
                (0b1000000, Rect(x: x + 2, y: y + 10, width: 10, height: 2)),
            ]
            for (bit, segment) in segments {
                canvas.fill(segment, RGB(mask & bit == bit ? JDSTheme.clockSegment : JDSTheme.clockSegmentOff))
            }
            x += digitWidth + 1
        }
        canvas.centeredText(
            DateFormatting.format(now, "%d/%m/%Y"),
            in: Rect(x: face.x + 2, y: face.y + 24, width: face.width - 4, height: 15),
            RGB(JDSTheme.clockSegment)
        )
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
