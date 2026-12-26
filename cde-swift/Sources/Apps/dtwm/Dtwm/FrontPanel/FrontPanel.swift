import CCairo
import CX11
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11
import DtPanelCore
import DtwmCore
import Foundation
import MotifTheme

final class FrontPanel {
    enum Control {
        case rootMenu
        case version
        case applet(String)
        case workspace(Int)
        case window(Window)
        case launch(String)
        case subpanel([ControlSpec])
        case none
    }

    private struct Button {
        let x: Int
        let y: Int
        let width: Int
        let height: Int
        let title: String
        let control: Control
        let active: Bool
        let iconPath: String?
        let subpanel: [ControlSpec]?
        let controlSpec: ControlSpec?
        let identity: String

        init(x: Int, width: Int, title: String, control: Control, active: Bool,
             iconPath: String? = nil, subpanel: [ControlSpec]? = nil,
             controlSpec: ControlSpec? = nil, identity: String,
             y: Int = 7, height: Int = 32) {
            self.x = x; self.y = y; self.width = width; self.height = height
            self.title = title; self.control = control; self.active = active
            self.iconPath = iconPath; self.subpanel = subpanel
            self.controlSpec = controlSpec; self.identity = identity
        }
    }

    /// What a button looks like, to find those that changed.
    private struct Face: Equatable {
        let rect: PixelRect
        let title: String
        let active: Bool
        let iconPath: String?
        let hasArrow: Bool
        let identity: String

        init(_ button: Button) {
            rect = PixelRect(x: button.x, y: button.y, width: button.width, height: button.height)
            title = button.title
            active = button.active
            iconPath = button.iconPath
            hasArrow = button.subpanel != nil
            identity = button.identity
        }
    }

    struct WindowTask: Equatable {
        let window: Window
        let title: String
        let active: Bool
        let minimized: Bool
    }

    private(set) var window: Window
    /// Logical pixels, like everything the panel lays out.
    static let height = 45
    var height: Int { Self.height }
    private let display: OpaquePointer
    private let root: Window
    private let visual: UnsafeMutablePointer<Visual>
    private let screen: Int32
    /// The applets at the right end: keyboard, network, sound, clock, ...
    var tray: AppletTray?
    /// The icons of other programs, left of the applets.
    var systemTray: SystemTray?
    private var workspaceNames: [String] = []
    private var currentWorkspace = 0
    private var windowTasks: [WindowTask] = []
    private var buttons: [Button] = []
    /// The buttons as last painted.
    private var faces: [Face] = []
    private static let launchLabel = "Launch"
    private lazy var launchWidth: Int = measure {
        PanelControls.launchButtonWidth($0, label: Self.launchLabel)
    } ?? 96
    /// Drawn pressed while the Launch menu is open.
    private var launchPressed = false
    private let controller: FrontPanelController
    private let iconLocator: IconLocator
    /// Decoded icons (SVG, PNG, XPM) by "path@size", painted into the rasters.
    private var iconSurfaces: [String: OpaquePointer] = [:]
    private let blitter: XImageBlitter
    /// Back buffers: the panel is composed off-screen and uploaded in one
    /// request, so it no longer flickers through gradient -> text -> icons.
    private let panelRaster = RasterSurface()
    private let subpanelRaster = RasterSurface()
    /// IconLocator walks several directories and extensions per lookup;
    /// the panel used to repeat that for every launcher on every repaint.
    private var iconPaths: [String: String?] = [:]
    private let xdndAware: Atom
    private let xdndEnter: Atom
    private let xdndPosition: Atom
    private let xdndStatus: Atom
    private let xdndLeave: Atom
    private let xdndDrop: Atom
    private let xdndFinished: Atom
    private let xdndSelection: Atom
    private let xdndTypeList: Atom
    private let uriList: Atom
    private let actionCopy: Atom
    private var popupWindow: Window = 0
    private var popupButtons: [Button] = []
    private var popupWidth = 0
    private var popupHeight = 0
    private var isVisible = false
    private var dropSource: Window = 0
    private var dropTarget: ControlSpec?
    private var dropAccepted = false

    init(display: OpaquePointer, root: Window, visual: UnsafeMutablePointer<Visual>, screen: Int32,
         blitter: XImageBlitter) {
        self.display = display
        self.blitter = blitter
        blitter.share(panelRaster)
        blitter.share(subpanelRaster)
        self.root = root
        self.visual = visual
        self.screen = screen
        let loader = FpLoader()
        controller = FrontPanelController(loader: loader)
        iconLocator = IconLocator(directories: loader.iconDirectories())
        let width = DisplayScale.screenWidth(display, screen)
        let y = max(0, DisplayScale.screenHeight(display, screen) - Self.height)
        var attributes = XSetWindowAttributes()
        attributes.override_redirect = 1
        window = XCreateWindow(
            display, root, 0, Int32(DisplayScale.physical(y)), UInt32(DisplayScale.physical(width)),
            UInt32(DisplayScale.physical(Self.height)), 0, 0, X11WindowClass.inputOutput,
            visual, 1 << 9, &attributes
        )
        xdndAware = XInternAtom(display, "XdndAware", 0)
        xdndEnter = XInternAtom(display, "XdndEnter", 0)
        xdndPosition = XInternAtom(display, "XdndPosition", 0)
        xdndStatus = XInternAtom(display, "XdndStatus", 0)
        xdndLeave = XInternAtom(display, "XdndLeave", 0)
        xdndDrop = XInternAtom(display, "XdndDrop", 0)
        xdndFinished = XInternAtom(display, "XdndFinished", 0)
        xdndSelection = XInternAtom(display, "XdndSelection", 0)
        xdndTypeList = XInternAtom(display, "XdndTypeList", 0)
        uriList = XInternAtom(display, "text/uri-list", 0)
        actionCopy = XInternAtom(display, "XdndActionCopy", 0)
        let version = [5]
        if window != 0 {
            version.withUnsafeBufferPointer { buffer in
                _ = XChangeProperty(
                    display, window, xdndAware, Atom(4), 32, 0,
                    buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                    1
                )
            }
            XSelectInput(display, window, (1 << 2) | (1 << 15) | (1 << 17))
        }
    }

    func show(workspaces: [String], current: Int) {
        guard window != 0 else { return }
        workspaceNames = workspaces
        currentWorkspace = current
        XMapRaised(display, window)
        isVisible = true
        render()
    }

    func toggleVisibility() {
        guard window != 0 else { return }
        // This desktop keeps its front panel fixed and visible. Legacy action
        // bindings may request a toggle, but they cannot hide the panel.
        XMapRaised(display, window)
        isVisible = true
        render()
    }

    func update(workspaces: [String], current: Int, windows: [WindowTask] = []) {
        guard workspaceNames != workspaces || currentWorkspace != current || windowTasks != windows else {
            return
        }
        workspaceNames = workspaces
        currentWorkspace = current
        windowTasks = windows
        render()
    }

    func setLaunchPressed(_ pressed: Bool) {
        guard pressed != launchPressed else { return }
        launchPressed = pressed
        render()
    }

    /// The clock's timer.
    func tick() {
        if tray?.clock.refresh() == true { render() }
    }

    /// Where applet `id` is on the screen, for its menu.
    func appletFrame(_ id: String) -> (x: Int, top: Int)? {
        guard let button = buttons.first(where: { $0.identity == "applet:" + id }) else { return nil }
        return (button.x, DisplayScale.screenHeight(display, screen) - height)
    }

    func control(at x: Int, y: Int) -> Control? {
        guard y >= 0, y < height else { return nil }
        guard let button = buttons.first(where: {
            x >= $0.x && x < $0.x + $0.width && y >= $0.y && y < $0.y + $0.height
        }) else {
            return nil
        }
        if let subpanel = button.subpanel, x >= button.x + button.width - 16 {
            return .subpanel(subpanel)
        }
        if let controlSpec = button.controlSpec {
            guard let command = controller.pushCommand(
                for: controlSpec, identity: button.identity
            ) else { return FrontPanel.Control.none }
            return .launch(command)
        }
        return button.control
    }

    func containsWindow(_ candidate: Window) -> Bool {
        candidate == window || candidate == popupWindow
    }

    func control(at x: Int, y: Int, in candidate: Window) -> Control? {
        if candidate == window {
            let result = control(at: x, y: y)
            if let result, case .subpanel(_) = result { return result }
            closeSubpanel()
            return result
        }
        guard candidate == popupWindow, y >= 0, y < popupHeight,
              let button = popupButtons.first(where: { y >= $0.x && y < $0.x + $0.width }) else {
            return nil
        }
        if let controlSpec = button.controlSpec {
            guard let command = controller.pushCommand(
                for: controlSpec, identity: button.identity
            ) else { return FrontPanel.Control.none }
            closeSubpanel()
            return .launch(command)
        }
        closeSubpanel()
        return button.control
    }

    func handleClientMessage(_ event: XClientMessageEvent) -> Bool {
        guard event.window == window else { return false }
        if event.message_type == xdndEnter {
            dropSource = Window(event.data.l.0)
            dropTarget = nil
            dropAccepted = offeredTypes(in: event).contains(uriList)
            return true
        }
        if event.message_type == xdndPosition {
            let source = Window(event.data.l.0)
            guard source == dropSource else { return true }
            let packed = UInt64(bitPattern: Int64(event.data.l.2))
            let rootX = DisplayScale.logical(Int(Int16(truncatingIfNeeded: packed >> 16)))
            let rootY = DisplayScale.logical(Int(Int16(truncatingIfNeeded: packed & 0xFFFF)))
            let panelY = DisplayScale.screenHeight(display, screen) - height
            let target = buttons.first(where: {
                rootX >= $0.x && rootX < $0.x + $0.width
                    && rootY >= panelY + 7 && rootY < panelY + height - 7
            })?.controlSpec
            dropTarget = target?.dropAction == nil ? nil : target
            let requestedAction = Atom(event.data.l.4)
            dropAccepted = dropAccepted && dropTarget != nil
                && (requestedAction == 0 || requestedAction == actionCopy)
            sendXdndStatus(to: source, accepted: dropAccepted)
            return true
        }
        if event.message_type == xdndLeave {
            resetDrop()
            return true
        }
        if event.message_type == xdndDrop {
            let source = Window(event.data.l.0)
            guard source == dropSource, dropAccepted, dropTarget != nil else {
                sendXdndFinished(to: source, success: false)
                resetDrop()
                return true
            }
            XConvertSelection(
                display, xdndSelection, uriList, xdndSelection, window,
                Time(truncatingIfNeeded: event.data.l.2)
            )
            return true
        }
        return false
    }

    func handleSelectionNotify(_ event: XSelectionEvent) -> String? {
        guard event.requestor == window, event.selection == xdndSelection else { return nil }
        defer { resetDrop() }
        var command: String?
        if event.property != 0, let control = dropTarget,
           let files = readDroppedFiles(property: event.property) {
            command = controller.dropCommand(for: control, files: files)
        }
        sendXdndFinished(to: dropSource, success: command != nil)
        return command
    }

    func showSubpanel(_ controls: [ControlSpec], anchorX: Int) {
        guard !controls.isEmpty else { return }
        closeSubpanel()
        let rowHeight = 32
        popupWidth = 196
        popupHeight = min(controls.count, max(1, DisplayScale.screenHeight(display, screen) / rowHeight - 2))
            * rowHeight + 4
        popupButtons = controls.prefix((popupHeight - 4) / rowHeight).enumerated().map { element in
            let index = element.offset
            let control = element.element
            let title = control.label
                ?? control.pushAction.flatMap { controller.label(for: $0) }
                ?? control.name
            let iconPath = control.icon.flatMap { iconPath(for: $0) }
            return Button(
                x: index * rowHeight + 2, width: rowHeight - 2,
                title: title, control: .none, active: false,
                iconPath: iconPath, subpanel: nil,
                controlSpec: control, identity: "subpanel:\(control.name)"
            )
        }
        var attributes = XSetWindowAttributes()
        attributes.override_redirect = 1
        let screenWidth = DisplayScale.screenWidth(display, screen)
        let screenHeight = DisplayScale.screenHeight(display, screen)
        let x = max(0, min(anchorX - popupWidth / 2, screenWidth - popupWidth))
        let y = max(0, screenHeight - height - popupHeight)
        popupWindow = XCreateWindow(
            display, root, Int32(DisplayScale.physical(x)), Int32(DisplayScale.physical(y)),
            UInt32(DisplayScale.physical(popupWidth)), UInt32(DisplayScale.physical(popupHeight)),
            1, 0, X11WindowClass.inputOutput, visual, 1 << 9, &attributes
        )
        XSelectInput(display, popupWindow, (1 << 2) | (1 << 15) | (1 << 17))
        XMapRaised(display, popupWindow)
        renderSubpanel()
    }

    /// Expose: re-upload the retained raster and re-copy the icons. Windows
    /// dragged across the panel used to trigger a full Cairo redraw (text,
    /// gradients, task buttons) for every motion step.
    func render(_ candidate: Window) -> Bool {
        if candidate == window {
            let width = DisplayScale.screenWidth(display, screen)
            if panelRaster.width == width, panelRaster.height == height {
                blitter.put(panelRaster, to: window)
            } else {
                render()
            }
            return true
        }
        if candidate == popupWindow {
            if subpanelRaster.width == popupWidth, subpanelRaster.height == popupHeight {
                blitter.put(subpanelRaster, to: popupWindow)
            } else {
                renderSubpanel()
            }
            return true
        }
        return false
    }

    /// The screen was resized (RandR): span the new width at the bottom.
    func relayout() {
        guard window != 0 else { return }
        let width = DisplayScale.screenWidth(display, screen)
        let y = max(0, DisplayScale.screenHeight(display, screen) - height)
        closeSubpanel()
        XMoveResizeWindow(display, window, 0, Int32(DisplayScale.physical(y)), UInt32(DisplayScale.physical(width)),
                          UInt32(DisplayScale.physical(height)))
        render()
    }

    func close() {
        guard window != 0 else { return }
        closeSubpanel()
        for surface in iconSurfaces.values { cairo_surface_destroy(surface) }
        iconSurfaces.removeAll()
        XDestroyWindow(display, window)
        window = 0
    }

    func render() {
        guard window != 0 else { return }
        let width = DisplayScale.screenWidth(display, screen)
        let isRetained = panelRaster.width == width && panelRaster.height == height
        guard panelRaster.prepare(width: width, height: height) else { return }
        buttons = makeButtons(availableWidth: width)
        let old = faces
        faces = buttons.map(Face.init)
        // The same buttons at the same places: only the changed ones are
        // painted and sent. The state of an applet is not in its button.
        guard isRetained, old.count == faces.count,
              zip(old, faces).allSatisfy({ $0.rect == $1.rect && $0.identity == $1.identity }) else {
            panelRaster.draw { context in drawPanel(context, width: width) }
            blitter.put(panelRaster, to: window)
            return
        }
        var damage = DamageRegion(limit: 8)
        for (before, now) in zip(old, faces) where before != now || now.identity.hasPrefix("applet:") {
            damage.add(now.rect.insetBy(-1, -1))
        }
        for rect in damage.rects {
            panelRaster.draw(clip: rect) { context in drawPanel(context, width: width, in: rect) }
        }
        for rect in damage.rects { blitter.put(panelRaster, rect: rect, to: window) }
    }

    private func iconPath(for name: String) -> String? {
        if let cached = iconPaths[name] { return cached }
        let resolved = iconLocator.path(for: name, resolution: .matchDisplay)
        iconPaths[name] = resolved
        return resolved
    }

    private func drawPanel(_ context: OpaquePointer, width: Int, in area: PixelRect? = nil) {
        PanelControls.bar(context, PixelRect(x: 0, y: 0, width: width, height: height))
        for (button, face) in zip(buttons, faces) where area.map({ face.rect.insetBy(-1, -1).touches($0) }) ?? true {
            draw(button, in: context)
        }
    }

    private func makeButtons(availableWidth: Int) -> [Button] {
        var result = [
            Button(x: 0, width: launchWidth, title: Self.launchLabel, control: .rootMenu, active: launchPressed,
                   iconPath: nil, subpanel: nil, controlSpec: nil, identity: "launch", y: 0, height: height),
        ]
        // The applets, right-aligned; measured once per layout.
        let applets = tray?.shown ?? []
        let appletWidths = measure { context in applets.map { $0.width(context) } } ?? applets.map { _ in 34 }
        let appletGap = 3
        let trayWidth = appletWidths.reduce(0, +) + appletGap * max(0, applets.count - 1)
        let trayX = availableWidth - trayWidth - 8
        var x = launchWidth + 8
        let launcherEnd = min(560, availableWidth * 2 / 5)
        for box in controller.configuration?.boxes ?? [] where !box.spec.delete {
            for node in box.controls where !node.control.delete {
                guard node.control.pushAction != nil || node.control.dropAction != nil
                    || node.subpanel != nil else { continue }
                let width = node.subpanel == nil ? 106 : 110
                guard x + width <= launcherEnd else { break }
                let title = node.control.label
                    ?? node.control.pushAction.flatMap { controller.label(for: $0) }
                    ?? node.control.name
                result.append(Button(
                    x: x, width: width, title: title,
                    control: .none, active: false,
                    iconPath: node.control.icon.flatMap { iconPath(for: $0) },
                    subpanel: node.subpanel?.controls,
                    controlSpec: node.control,
                    identity: "main:\(box.spec.name):\(node.control.name)"
                ))
                x += width + 3
            }
        }
        // Workspace switcher: two rows, so four workspaces make a 2x2 grid.
        let workspaceColumns = (workspaceNames.count + 1) / 2
        let workspaceGap = 2
        let workspaceWidth = min(88, max(48, (workspaceNames.map(\.count).max() ?? 0) * 7 + 14))
        let workspaceTotal = workspaceColumns * (workspaceWidth + workspaceGap)
        let iconsWidth = systemTray?.width ?? 0
        let iconsX = trayX - (iconsWidth == 0 ? 0 : iconsWidth + 6)
        if iconsWidth > 0 { systemTray?.place(x: iconsX) }
        let workspaceStart = iconsX - workspaceTotal - (applets.isEmpty && iconsWidth == 0 ? 0 : 6)
        let taskStart = min(x + 4, workspaceStart)
        let taskAreaWidth = max(0, workspaceStart - taskStart - 4)
        // Keep every managed top-level window reachable from the panel. The
        // old cap silently dropped tasks once the task area filled up, which
        // made open windows impossible to restore from the panel.
        let taskColumns = (windowTasks.count + 1) / 2
        let taskGap = taskColumns > 1 ? min(2, taskAreaWidth / (taskColumns - 1)) : 0
        let taskButtonWidth = taskColumns > 0
            ? max(1, (taskAreaWidth - taskGap * (taskColumns - 1)) / taskColumns)
            : 0
        for (index, task) in windowTasks.enumerated() {
            let column = index / 2
            let row = index % 2
            result.append(Button(
                x: taskStart + column * (taskButtonWidth + taskGap), width: taskButtonWidth,
                title: task.title, control: .window(task.window), active: task.active,
                identity: "window:\(task.window)", y: 2 + row * 21, height: 20
            ))
        }
        for index in workspaceNames.indices {
            result.append(Button(
                x: workspaceStart + index % workspaceColumns * (workspaceWidth + workspaceGap),
                width: workspaceWidth, title: workspaceNames[index],
                control: .workspace(index), active: index == currentWorkspace,
                identity: "workspace:\(index)", y: 2 + index / workspaceColumns * 21, height: 20
            ))
        }
        var appletX = trayX
        for (applet, width) in zip(applets, appletWidths) {
            result.append(Button(
                x: appletX, width: width, title: applet.title, control: .applet(applet.id), active: false,
                identity: "applet:" + applet.id, y: 3, height: 39
            ))
            appletX += width + appletGap
        }
        return result
    }

    private func draw(_ button: Button, in context: OpaquePointer) {
        let rect = PixelRect(x: button.x, y: button.y, width: button.width, height: button.height)
        switch button.control {
        case .rootMenu:
            PanelControls.launchButton(context, rect, label: button.title, pressed: button.active)
        case .applet(let id):
            tray?.applet(id)?.draw(context, rect)
        default:
            let hasArrow = button.subpanel != nil
            var isTask = false
            if case .window = button.control { isTask = true }
            PanelControls.button(context, rect, label: button.title, active: button.active,
                                 leading: button.iconPath == nil ? 0 : 24, trailing: hasArrow ? 12 : 0,
                                 centered: !isTask && button.iconPath == nil)
            if hasArrow {
                PanelControls.arrow(context, x: Double(rect.maxX) - 9, y: Double(rect.y) + 16, .up)
            }
            paintIcon(button.iconPath, in: context, x: button.x + 5, y: 13, size: 20)
        }
    }

    private func renderSubpanel() {
        guard popupWindow != 0, subpanelRaster.prepare(width: popupWidth, height: popupHeight) else { return }
        subpanelRaster.draw { context in drawSubpanel(context) }
        blitter.put(subpanelRaster, to: popupWindow)
    }

    private func drawSubpanel(_ context: OpaquePointer) {
        PanelControls.bar(context, PixelRect(x: 0, y: 0, width: popupWidth, height: popupHeight))
        for (index, button) in popupButtons.enumerated() {
            PanelControls.button(context, PixelRect(x: 2, y: index * 32 + 2, width: popupWidth - 4, height: 30),
                                 label: button.title, active: false, leading: 28, centered: false)
            paintIcon(button.iconPath, in: context, x: 8, y: index * 32 + 7, size: 18)
        }
    }

    /// Paints the icon at `path` (any format DesktopIconCache decodes) into
    /// the raster, so an Expose only re-copies the raster.
    private func paintIcon(_ path: String?, in context: OpaquePointer, x: Int, y: Int, size: Int) {
        guard let path else { return }
        let key = "\(path)@\(size)"
        if iconSurfaces[key] == nil, let decoded = DesktopIconCache.decode(path, size: size) {
            iconSurfaces[key] = decoded
        }
        guard let surface = iconSurfaces[key] else { return }
        cairo_save(context)
        cairo_set_source_surface(context, surface, Double(x), Double(y))
        cairo_paint(context)
        cairo_restore(context)
    }

    private func closeSubpanel() {
        if popupWindow != 0 { XDestroyWindow(display, popupWindow) }
        popupWindow = 0
        popupButtons.removeAll()
        popupWidth = 0
        popupHeight = 0
    }

    private func offeredTypes(in event: XClientMessageEvent) -> [Atom] {
        if event.data.l.1 & 1 != 0 {
            return readAtoms(window: Window(event.data.l.0), property: xdndTypeList)
        }
        return [event.data.l.2, event.data.l.3, event.data.l.4].map { Atom($0) }
    }

    private func readAtoms(window source: Window, property: Atom) -> [Atom] {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, source, property, 0, 4096, 0, Atom(4),
            &type, &format, &count, &remaining, &data
        )
        defer { if let data { XFree(data) } }
        guard status == 0, format == 32, let data else { return [] }
        return data.withMemoryRebound(to: Int.self, capacity: Int(count)) { values in
            (0..<Int(count)).map { Atom(values[$0]) }
        }
    }

    private func readDroppedFiles(property: Atom) -> [String]? {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, window, property, 0, 1 << 20, 1, Atom(0),
            &type, &format, &count, &remaining, &data
        )
        defer { if let data { XFree(data) } }
        XDeleteProperty(display, window, property)
        guard status == 0, type == uriList, format == 8, let data else { return nil }
        let text = String(decoding: UnsafeBufferPointer(start: data, count: Int(count)), as: UTF8.self)
        let files = text.split(whereSeparator: \.isNewline).compactMap { raw -> String? in
            let line = String(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#"),
                  let url = URL(string: line), url.isFileURL else { return nil }
            return url.path
        }
        return files.isEmpty ? nil : files
    }

    private func sendXdndStatus(to source: Window, accepted: Bool) {
        var message = XEvent()
        message.xclient.type = 33
        message.xclient.display = display
        message.xclient.window = source
        message.xclient.message_type = xdndStatus
        message.xclient.format = 32
        message.xclient.data.l.0 = Int(window)
        message.xclient.data.l.1 = accepted ? 1 : 0
        message.xclient.data.l.2 = 0
        message.xclient.data.l.3 = 0
        message.xclient.data.l.4 = accepted ? Int(actionCopy) : 0
        XSendEvent(display, source, 0, 0, &message)
        XFlush(display)
    }

    private func sendXdndFinished(to source: Window, success: Bool) {
        guard source != 0 else { return }
        var message = XEvent()
        message.xclient.type = 33
        message.xclient.display = display
        message.xclient.window = source
        message.xclient.message_type = xdndFinished
        message.xclient.format = 32
        message.xclient.data.l.0 = Int(window)
        message.xclient.data.l.1 = success ? 1 : 0
        message.xclient.data.l.2 = success ? Int(actionCopy) : 0
        XSendEvent(display, source, 0, 0, &message)
        XFlush(display)
    }

    private func resetDrop() {
        dropSource = 0
        dropTarget = nil
        dropAccepted = false
    }

    /// Text metrics outside a paint pass (layout needs widths first).
    private func measure<T>(_ body: (OpaquePointer) -> T) -> T? {
        guard let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 1, 1) else { return nil }
        defer { cairo_surface_destroy(surface) }
        cairo_surface_set_device_scale(surface, Double(DisplayScale.factor), Double(DisplayScale.factor))
        guard let context = cairo_create(surface) else { return nil }
        defer { cairo_destroy(context) }
        return body(context)
    }
}
