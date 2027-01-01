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
#endif

extension PanelApp {
    // MARK: - Работни пространства (EWMH)

    func readWorkspaces() {
        if let info = desktop.longs(of: canvas.root, "_MOTIF_WM_INFO"), info.count >= 2, info[1] != 0,
           let list = desktop.longs(of: Window(info[1]), "_DT_WORKSPACE_LIST"), !list.isEmpty {
            let wm = Window(info[1])
            if edsWmWindow != wm {
                edsWmWindow = wm
                XSelectInput(canvas.display, wm, XEventMask.propertyChange)
            }
            edsWorkspaces = list
            edsWorkspaceInfoAtoms = Set(list.compactMap { id in
                guard let name = desktop.name(of: Atom(id)) else { return nil }
                return desktop.atom("_DT_WORKSPACE_INFO_\(name)")
            })
            workspaceCount = list.count
            let current = desktop.longs(of: wm, "_DT_WORKSPACE_CURRENT")?.first
            currentWorkspace = current.flatMap { list.firstIndex(of: $0) } ?? 0
            workspaceNames = list.map { id in
                guard let name = desktop.name(of: Atom(id)) else { return "" }
                return desktop.strings(of: wm, "_DT_WORKSPACE_INFO_\(name)").first ?? name
            }
            return
        }
        edsWmWindow = nil
        edsWorkspaces = []
        edsWorkspaceInfoAtoms.removeAll()
        if options.workspaces == nil, let n = desktop.longs(of: canvas.root, "_NET_NUMBER_OF_DESKTOPS")?.first, n > 0 {
            workspaceCount = n
        }
        currentWorkspace = desktop.longs(of: canvas.root, "_NET_CURRENT_DESKTOP")?.first ?? 0
        workspaceNames = desktop.strings(of: canvas.root, "_NET_DESKTOP_NAMES")
    }

    func relayoutIfNeeded(force: Bool = false) {
        func makeLayout() -> PanelLayout {
            PanelLayout.dock(config, metrics: metrics, workspaceCount: workspaceCount,
                             displayWidth: canvas.screenWidth,
                             activeWindowCount: clients.count,
                             activeWindowOffset: taskWindowOffset,
                             startWidth: launchWidth)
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
        let w = layout.width, h = layout.height
        if w != windowWidth || h != windowHeight {
            windowWidth = w
            windowHeight = h
            XResizeWindow(canvas.display, canvas.window, UInt32(DisplayScale.physical(w)), UInt32(DisplayScale.physical(h)))
            canvas.resizeBuffer(width: w, height: h)
            scene.invalidate()
        }
        XMoveWindow(canvas.display, canvas.window, 0, Int32(DisplayScale.physical(canvas.screenHeight - h)))
        publishStrut(x: 0)
        needsRedraw = true
    }

    func readClients() {
        // Client list order is stable as windows are raised. Use stacking order
        // only for WMs that do not publish the EWMH client list.
        let ids = desktop.longs(of: canvas.root, "_NET_CLIENT_LIST")
            ?? desktop.longs(of: canvas.root, "_NET_CLIENT_LIST_STACKING") ?? []
        let shownDesktop = desktop.longs(of: canvas.root, "_NET_CURRENT_DESKTOP")?.first ?? currentWorkspace
        let activeWindow = desktop.longs(of: canvas.root, "_NET_ACTIVE_WINDOW")?.first
        let activeChanged = activeWindow != lastActiveWindow
        lastActiveWindow = activeWindow
        var found: [DesktopClient] = []

        var seen: Set<Int> = []
        var listed: [Window: ClientProperties] = [:]
        for id in ids where seen.insert(id).inserted {
            let window = Window(id)
            // dtwm lists docks too. Selecting PropertyNotify on our own
            // window would replace its event mask and end all mouse input.
            guard !isMenuWindow(window), window != edsWmWindow else { continue }
            let properties = properties(of: window)
            listed[window] = properties
            guard properties.showsInTaskbar, (properties.desktop ?? shownDesktop) == shownDesktop,
                  let title = properties.title, !title.isEmpty else { continue }
            found.append(DesktopClient(window: window, title: title, isActive: activeWindow == id,
                                       isMinimized: properties.isMinimized))
        }
        clients = found
        clientProperties = listed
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

    /// The properties of a listed window; asks only for what is not known.
    private func properties(of window: Window) -> ClientProperties {
        var properties: ClientProperties
        if let known = clientProperties[window] {
            properties = known
        } else {
            // Subscribe before reading, so that a WM_NAME that arrives late is
            // noticed as soon as it is set.
            XSelectInput(canvas.display, window, XEventMask.propertyChange)
            let types = desktop.longs(of: window, "_NET_WM_WINDOW_TYPE") ?? []
            let states = desktop.longs(of: window, "_NET_WM_STATE") ?? []
            let place = desktop.longs(of: window, "_NET_WM_DESKTOP")?.first
            func has(_ values: [Int], _ name: String) -> Bool { values.contains(Int(desktop.atom(name))) }
            properties = ClientProperties(
                showsInTaskbar: !has(types, "_NET_WM_WINDOW_TYPE_DOCK") && !has(types, "_NET_WM_WINDOW_TYPE_DESKTOP")
                    && !has(states, "_NET_WM_STATE_SKIP_TASKBAR"),
                isMinimized: has(states, "_NET_WM_STATE_HIDDEN"),
                desktop: place == 0xFFFF_FFFF ? nil : place
            )
        }
        if properties.showsInTaskbar, properties.title == nil {
            properties.title = desktop.strings(of: window, "_NET_WM_VISIBLE_NAME").first
                ?? desktop.strings(of: window, "_NET_WM_NAME").first
                ?? desktop.strings(of: window, "WM_NAME").first
                ?? ""
        }
        return properties
    }

    /// Some programs change their title many times a second; it is shown at
    /// most ten times.
    func scheduleTitleRefresh() {
        guard !scheduler.isScheduled("titles") else {
            titleRefreshPending = true
            return
        }
        clientRefreshPending = true
        scheduler.schedule("titles", after: 0.1) { [unowned self] in
            guard titleRefreshPending else { return }
            titleRefreshPending = false
            scheduleTitleRefresh()
        }
    }

    func scheduleWindowRefresh(workspaces: Bool = false) {
        workspaceRefreshPending = workspaceRefreshPending || workspaces
        clientRefreshPending = true
    }

    /// X property bursts commonly describe one logical state change (client
    /// list, active window, desktop, and window state). Query the server once
    /// after draining the current event batch instead of rescanning every
    /// client for each individual notification.
    func flushPendingWindowRefresh() {
        let shown = (clients, taskWindowOffset)
        let workspacesChanged = workspaceRefreshPending
        if workspaceRefreshPending {
            workspaceRefreshPending = false
            readWorkspaces()
            clientRefreshPending = true
        }
        guard clientRefreshPending else { return }
        clientRefreshPending = false
        readClients()
        guard workspacesChanged || shown != (clients, taskWindowOffset) else { return }
        relayoutIfNeeded()
        needsRedraw = true
    }
}
