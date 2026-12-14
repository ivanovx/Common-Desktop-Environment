import CX11
import DtPanelCore
import Foundation

struct Options {
    var fpFiles: [String] = []
    var iconDirs: [String] = []
    var displayName: String?
    var dump = false
    var demo = false
    var stats = false
    var noWM = false          // override-redirect: без декорации от window manager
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

final class PanelApp {
    private let options: Options
    private let config: FpConfiguration
    private let actions: ActionRegistry
    private let locator: IconLocator
    private let canvas: XCanvas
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

    private var pressed: LayoutItem.Kind?
    private var lastClick: (kind: LayoutItem.Kind, time: Date)?
    private var popup: Popup?
    private var animations: [String: (start: Date, animation: Animation)] = [:]
    private var busyUntil = Date.distantPast
    private var iconCache: [String: RGBAImage?] = [:]
    private var tasks: [Task<Void, Never>] = []
    private var running = true
    private var needsRedraw = true
    private var wmDelete: Atom = 0

    init?(options: Options, config: FpConfiguration, actions: ActionRegistry, iconDirs: [String]) {
        self.options = options
        self.config = config
        self.actions = actions
        self.locator = IconLocator(directories: iconDirs)

        guard let display = XOpenDisplay(options.displayName) else {
            FileHandle.standardError.write(Data("dtpanel: не мога да отворя X дисплея\n".utf8))
            return nil
        }
        guard let c = XCanvas(display: display) else { return nil }
        canvas = c
        statusHeight = options.stats ? 14 : 0

        let wsCount = options.workspaces ?? 4   // Dtwm.defs: workspaceCount 4 на екран 0
        workspaceCount = wsCount
        metrics = PanelMetrics.make(resolution: config.panel.resolution, displayWidth: c.screenWidth,
                                    showLabels: config.panel.displayControlLabels)
        layout = PanelLayout.compute(config, metrics: metrics, workspaceCount: wsCount)
    }

    deinit {
        for t in tasks { t.cancel() }
    }

    // MARK: - Стартиране

    func run() {
        setupWindow()
        readWorkspaces()
        relayoutIfNeeded(force: true)
        startCollectors()

        let started = Date()
        let fd = XConnectionNumber(canvas.display)
        while running {
            while XPending(canvas.display) > 0 {
                var ev = XEvent()
                XNextEvent(canvas.display, &ev)
                handle(&ev)
            }
            if state.takeDirty() { needsRedraw = true }
            if needsRedraw { redraw() }
            if let limit = options.screenshotAfter, Date().timeIntervalSince(started) > limit { running = false }

            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            _ = poll(&pfd, 1, animations.isEmpty ? 200 : 40)
            if !animations.isEmpty { needsRedraw = true }
        }
        for t in tasks { t.cancel() }
        closePopup()
    }

    private func setupWindow() {
        let mask = XConst.buttonPressMask | XConst.buttonReleaseMask | XConst.pointerMotionMask
            | XConst.exposureMask | XConst.structureNotifyMask
        let pos = PanelLayout.placement(geometry: config.panel.geometry,
                                        screenWidth: canvas.screenWidth, screenHeight: canvas.screenHeight,
                                        width: layout.width, height: layout.height + statusHeight)
        windowWidth = layout.width
        windowHeight = layout.height + statusHeight
        let win = canvas.makeWindow(x: pos.x, y: pos.y, width: windowWidth, height: windowHeight,
                                    overrideRedirect: options.noWM, eventMask: mask)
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
        wmDelete = canvas.atom("WM_DELETE_WINDOW")
        XSetWMProtocols(canvas.display, win, &wmDelete, 1)

        XSelectInput(canvas.display, canvas.root, XConst.propertyChangeMask)
        XMapRaised(canvas.display, win)
        publishStrut(x: pos.x)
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

        if options.stats {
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
        if options.workspaces == nil, let n = canvas.longs(of: canvas.root, "_NET_NUMBER_OF_DESKTOPS")?.first, n > 0 {
            workspaceCount = n
        }
        currentWorkspace = canvas.longs(of: canvas.root, "_NET_CURRENT_DESKTOP")?.first ?? 0
        workspaceNames = canvas.stringList(of: canvas.root, "_NET_DESKTOP_NAMES") ?? []
    }

    private func relayoutIfNeeded(force: Bool = false) {
        let newLayout = PanelLayout.compute(config, metrics: metrics, workspaceCount: workspaceCount)
        guard force || newLayout != layout else { return }
        layout = newLayout
        let w = layout.width, h = layout.height + statusHeight
        if w != windowWidth || h != windowHeight {
            windowWidth = w
            windowHeight = h
            XResizeWindow(canvas.display, canvas.window, UInt32(w), UInt32(h))
            canvas.resizeBuffer(width: w, height: h)
            let pos = PanelLayout.placement(geometry: config.panel.geometry,
                                            screenWidth: canvas.screenWidth, screenHeight: canvas.screenHeight,
                                            width: w, height: h)
            XMoveWindow(canvas.display, canvas.window, Int32(pos.x), Int32(pos.y))
            publishStrut(x: pos.x)
        }
        needsRedraw = true
    }

    // MARK: - Събития

    private func handle(_ ev: inout XEvent) {
        switch ev.type {
        case XConst.expose:
            if ev.xexpose.window == canvas.window { if ev.xexpose.count == 0 { canvas.present() } }
            else if let p = popup, ev.xexpose.window == p.canvas.window { drawPopup(); }

        case XConst.configureNotify:
            break

        case XConst.propertyNotify:
            if ev.xproperty.window == canvas.root || ev.xproperty.window == cdeWmWindow {
                let oldCount = workspaceCount, oldCur = currentWorkspace, oldNames = workspaceNames
                readWorkspaces()
                if oldCount != workspaceCount { relayoutIfNeeded() }
                if oldCur != currentWorkspace || oldNames != workspaceNames { needsRedraw = true }
            }

        case XConst.clientMessage:
            if ev.xclient.data.l.0 == Int(wmDelete) { running = false }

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
        if e.button == 3, let item = item, case .handle = item.kind {
            running = false // десен бутон върху дръжката затваря панела
            return
        }
        guard e.button == 1, let it = item else { return }
        switch it.kind {
        case .control, .switchControl, .subpanelArrow:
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
        case .handle:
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
        popup = nil
        needsRedraw = true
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

    private var effectiveResolution: PanelResolution {
        switch metrics.iconSize {
        case 48: return .high
        case 32: return .medium
        default: return .low
        }
    }

    private func image(named name: String) -> RGBAImage? {
        let key = "\(name)|\(metrics.iconSize)"
        if let cached = iconCache[key] { return cached }
        let img = locator.load(name, resolution: effectiveResolution)?.fitted(into: metrics.iconSize)
        iconCache[key] = img
        return img
    }

    private func drawIcon(named name: String?, in r: Rect, on c: XCanvas, fallbackLabel: String) {
        if let name = name, let img = image(named: name) {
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
        canvas.fill(full, bg)

        for item in layout.items { draw(item, snap) }

        if options.stats {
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

        case .subpanelArrow:
            let isOpen = popup?.owner == item.kind
            canvas.bevel(r, base: bg, raised: !isOpen, thickness: 1)
            let cx = r.x + r.width / 2, cy = r.y + r.height / 2
            canvas.triangle([(cx - 6, cy + 3), (cx + 6, cy + 3), (cx, cy - 4)], Palette.text)

        case .workspace(let i):
            let active = i == currentWorkspace
            let base = active ? Palette.activeWorkspace : bg
            canvas.fill(r, base)
            canvas.bevel(r, base: base, raised: !active, thickness: 2)
            let label = i < workspaceNames.count ? workspaceNames[i] : "\(i + 1)"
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
        let iconRect = Rect(x: r.x + metrics.padding + off, y: r.y + metrics.padding + off,
                            width: metrics.iconSize, height: metrics.iconSize)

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
