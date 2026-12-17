import CCairo
import CX11
import MotifControls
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
        case clock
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

    struct WindowTask: Equatable {
        let window: Window
        let title: String
        let active: Bool
        let minimized: Bool
    }

    private(set) var window: Window
    let height = 45
    private let display: OpaquePointer
    private let root: Window
    private let visual: UnsafeMutablePointer<Visual>
    private let screen: Int32
    private let clockFormatter: DateFormatter
    private let dateFormatter: DateFormatter
    private var workspaceNames: [String] = []
    private var currentWorkspace = 0
    private var windowTasks: [WindowTask] = []
    private var buttons: [Button] = []
    private var clockText = ""
    private var dateText = ""
    /// Width of the clock container, sized to the wider of its two lines.
    private var clockWidth = 84
    private static let launchLabel = "Launch"
    private lazy var launchWidth: Int = measure {
        PanelControls.launchButtonWidth($0, label: Self.launchLabel)
    } ?? 96
    /// Drawn pressed while the Launch menu is open.
    private var launchPressed = false
    private let controller: FrontPanelController
    private let iconLocator: IconLocator
    private let bitmapCache: IconBitmapCache
    private let iconGC: GC?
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
        self.root = root
        self.visual = visual
        self.screen = screen
        let clockFormatter = DateFormatter()
        clockFormatter.locale = Locale(identifier: "en_US_POSIX")
        clockFormatter.dateFormat = "HH:mm"
        self.clockFormatter = clockFormatter
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale.current
        dateFormatter.setLocalizedDateFormatFromTemplate("EEE d MMM y")
        self.dateFormatter = dateFormatter
        let loader = FpLoader()
        controller = FrontPanelController(loader: loader)
        iconLocator = IconLocator(directories: loader.iconDirectories())
        let width = Int(XDisplayWidth(display, screen))
        let y = max(0, Int(XDisplayHeight(display, screen)) - height)
        var attributes = XSetWindowAttributes()
        attributes.override_redirect = 1
        window = XCreateWindow(
            display, root, 0, Int32(y), UInt32(width), UInt32(height), 0, 0, X11WindowClass.inputOutput,
            visual, 1 << 9, &attributes
        )
        bitmapCache = IconBitmapCache(display: display, root: root, screen: screen, bitmapDirectory: nil)
        iconGC = window == 0 ? nil : XCreateGC(display, window, 0, nil)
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
        updateClock()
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

    func tick() {
        let old = (clockText, dateText)
        updateClock()
        if old != (clockText, dateText) { render() }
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
            let rootX = Int(Int16(truncatingIfNeeded: packed >> 16))
            let rootY = Int(Int16(truncatingIfNeeded: packed & 0xFFFF))
            let panelY = Int(XDisplayHeight(display, screen)) - height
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
        popupHeight = min(controls.count, max(1, Int(XDisplayHeight(display, screen)) / rowHeight - 2))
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
        let screenWidth = Int(XDisplayWidth(display, screen))
        let screenHeight = Int(XDisplayHeight(display, screen))
        let x = max(0, min(anchorX - popupWidth / 2, screenWidth - popupWidth))
        let y = max(0, screenHeight - height - popupHeight)
        popupWindow = XCreateWindow(
            display, root, Int32(x), Int32(y), UInt32(popupWidth), UInt32(popupHeight),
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
            let width = Int(XDisplayWidth(display, screen))
            if panelRaster.width == width, panelRaster.height == height {
                blitter.put(panelRaster, to: window)
                for button in buttons { drawIcon(button, in: window, x: button.x + 5, y: 13, size: 20) }
            } else {
                render()
            }
            return true
        }
        if candidate == popupWindow {
            if subpanelRaster.width == popupWidth, subpanelRaster.height == popupHeight {
                blitter.put(subpanelRaster, to: popupWindow)
                for (index, button) in popupButtons.enumerated() {
                    drawIcon(button, in: popupWindow, x: 8, y: index * 32 + 7, size: 18)
                }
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
        let width = Int(XDisplayWidth(display, screen))
        let y = max(0, Int(XDisplayHeight(display, screen)) - height)
        closeSubpanel()
        XMoveResizeWindow(display, window, 0, Int32(y), UInt32(width), UInt32(height))
        render()
    }

    func close() {
        guard window != 0 else { return }
        closeSubpanel()
        if let iconGC { XFreeGC(display, iconGC) }
        XDestroyWindow(display, window)
        window = 0
    }

    func render() {
        guard window != 0 else { return }
        let width = Int(XDisplayWidth(display, screen))
        guard panelRaster.prepare(width: width, height: height) else { return }
        buttons = makeButtons(availableWidth: width)
        panelRaster.draw { context in drawPanel(context, width: width) }
        blitter.put(panelRaster, to: window)
        for button in buttons {
            drawIcon(button, in: window, x: button.x + 5, y: 13, size: 20)
        }
    }

    private func iconPath(for name: String) -> String? {
        if let cached = iconPaths[name] { return cached }
        let resolved = iconLocator.path(for: name, resolution: .matchDisplay)
        iconPaths[name] = resolved
        return resolved
    }

    private func drawPanel(_ context: OpaquePointer, width: Int) {
        let gradient = cairo_pattern_create_linear(0, 0, 0, Double(height))
        cairo_pattern_add_color_stop_rgb(gradient, 0, 0.84, 0.85, 0.86)
        cairo_pattern_add_color_stop_rgb(gradient, 0.45, 0.76, 0.78, 0.80)
        cairo_pattern_add_color_stop_rgb(gradient, 1, 0.62, 0.65, 0.68)
        cairo_rectangle(context, 0, 0, Double(width), Double(height))
        cairo_set_source(context, gradient)
        cairo_fill(context)
        cairo_pattern_destroy(gradient)
        cairo_set_source_rgb(context, 0.98, 0.98, 0.98)
        cairo_move_to(context, 0, 1)
        cairo_line_to(context, Double(width), 1)
        cairo_set_line_width(context, 1)
        cairo_stroke(context)
        for button in buttons { draw(button, in: context) }
    }

    private func makeButtons(availableWidth: Int) -> [Button] {
        var result = [
            Button(x: 0, width: launchWidth, title: Self.launchLabel, control: .rootMenu, active: launchPressed,
                   iconPath: nil, subpanel: nil, controlSpec: nil, identity: "launch", y: 0, height: height),
        ]
        let clockX = availableWidth - clockWidth - 8
        var x = launchWidth + 8
        let launcherEnd = min(420, availableWidth / 3)
        for box in controller.configuration?.boxes ?? [] where !box.spec.delete {
            for node in box.controls where !node.control.delete {
                guard node.control.pushAction != nil || node.control.dropAction != nil
                    || node.subpanel != nil else { continue }
                let width = 76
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
                x += width + 4
            }
        }
        let workspaceWidths = workspaceNames.map { min(76, max(48, $0.count * 7 + 20)) }
        let workspaceGap = 2
        let workspaceTotal = workspaceWidths.reduce(0, +)
            + max(0, workspaceWidths.count - 1) * workspaceGap
        let workspaceStart = clockX - workspaceTotal - 6
        let taskStart = min(x + 4, workspaceStart)
        let taskAreaWidth = max(0, workspaceStart - taskStart)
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
            let maximumTitleLength = max(1, taskButtonWidth / 7)
            let title = task.title.count > maximumTitleLength
                ? (maximumTitleLength > 1
                    ? String(task.title.prefix(maximumTitleLength - 1)) + "…"
                    : String(task.title.prefix(1)))
                : task.title
            result.append(Button(
                x: taskStart + column * (taskButtonWidth + taskGap), width: taskButtonWidth,
                title: title, control: .window(task.window), active: task.active,
                identity: "window:\(task.window)", y: 2 + row * 21, height: 20
            ))
        }
        var workspaceX = workspaceStart
        for index in workspaceNames.indices {
            let title = workspaceNames[index]
            let width = workspaceWidths[index]
            result.append(Button(
                x: workspaceX, width: width, title: title,
                control: .workspace(index), active: index == currentWorkspace,
                iconPath: nil, subpanel: nil, controlSpec: nil, identity: "workspace:\(index)"
            ))
            workspaceX += width + workspaceGap
        }
        result.append(Button(
            x: clockX, width: clockWidth,
            title: clockText, control: .clock, active: false,
            iconPath: nil, subpanel: nil, controlSpec: nil, identity: "clock",
            y: 3, height: 39
        ))
        return result
    }

    private func draw(_ button: Button, in context: OpaquePointer) {
        let x = Double(button.x)
        let y = Double(button.y)
        let width = Double(button.width)
        let height = Double(button.height)
        let top = button.active ? RGBColor(hex: 0x637D98) : RGBColor(hex: 0xF0F1F2)
        let bottom = button.active ? RGBColor(hex: 0x405A75) : RGBColor(hex: 0xC5C8CB)
        let gradient = cairo_pattern_create_linear(0, y, 0, y + height)
        cairo_pattern_add_color_stop_rgb(gradient, 0, top.red, top.green, top.blue)
        cairo_pattern_add_color_stop_rgb(gradient, 1, bottom.red, bottom.green, bottom.blue)
        if case .rootMenu = button.control {
            cairo_pattern_destroy(gradient)
            PanelControls.launchButton(context, PixelRect(x: button.x, y: button.y, width: button.width,
                                                          height: button.height),
                                       label: button.title, pressed: button.active)
            return
        }
        cairo_rectangle(context, x, y, width, height)
        cairo_set_source(context, gradient)
        cairo_fill_preserve(context)
        cairo_pattern_destroy(gradient)
        cairo_set_source_rgb(context, 0.38, 0.41, 0.44)
        cairo_set_line_width(context, 1)
        cairo_stroke(context)
        if case .clock = button.control {
            PanelControls.lcdClock(context, PixelRect(x: button.x, y: button.y, width: button.width,
                                                      height: button.height), time: clockText, date: dateText)
            return
        }
        CairoFonts.select(context, "Sans", bold: button.active)
        cairo_set_font_size(context, 11)
        var extents = cairo_text_extents_t()
        button.title.withCString { cairo_text_extents(context, $0, &extents) }
        cairo_set_source_rgb(
            context,
            button.active ? 1 : 0.15,
            button.active ? 1 : 0.16,
            button.active ? 1 : 0.17
        )
        button.title.withCString {
            cairo_move_to(context, x + max(button.iconPath == nil ? 6 : 28, (width - extents.width) / 2),
                          y + height * 0.63)
            cairo_show_text(context, $0)
        }
        if button.subpanel != nil {
            cairo_move_to(context, x + width - 12, y + height * 0.32)
            cairo_line_to(context, x + width - 5, y + height * 0.32)
            cairo_line_to(context, x + width - 8.5, y + height * 0.58)
            cairo_close_path(context)
            cairo_fill(context)
        }
    }

    private func renderSubpanel() {
        guard popupWindow != 0, subpanelRaster.prepare(width: popupWidth, height: popupHeight) else { return }
        subpanelRaster.draw { context in drawSubpanel(context) }
        blitter.put(subpanelRaster, to: popupWindow)
        for (index, button) in popupButtons.enumerated() {
            drawIcon(button, in: popupWindow, x: 8, y: index * 32 + 7, size: 18)
        }
    }

    private func drawSubpanel(_ context: OpaquePointer) {
        cairo_set_source_rgb(context, 0.88, 0.89, 0.90)
        cairo_paint(context)
        for (index, button) in popupButtons.enumerated() {
            let y = Double(index * 32 + 2)
            cairo_set_source_rgb(context, 0.94, 0.95, 0.96)
            cairo_rectangle(context, 2, y, Double(popupWidth - 4), 30)
            cairo_fill_preserve(context)
            cairo_set_source_rgb(context, 0.35, 0.38, 0.41)
            cairo_set_line_width(context, 1)
            cairo_stroke(context)
            CairoFonts.select(context, "Sans", bold: false)
            cairo_set_font_size(context, 11)
            cairo_set_source_rgb(context, 0.12, 0.13, 0.14)
            button.title.withCString {
                cairo_move_to(context, 34, y + 19)
                cairo_show_text(context, $0)
            }
        }
    }

    private func drawIcon(_ button: Button, in target: Window, x: Int, y: Int, size: Int) {
        guard let iconPath = button.iconPath,
              let bitmap = bitmapCache.bitmap(named: iconPath),
              let iconGC else { return }
        let drawWidth = min(size, Int(bitmap.width))
        let drawHeight = min(size, Int(bitmap.height))
        let drawX = x + (size - drawWidth) / 2
        let drawY = y + (size - drawHeight) / 2
        if bitmap.mask != 0 {
            XSetClipMask(display, iconGC, bitmap.mask)
            XSetClipOrigin(display, iconGC, Int32(drawX), Int32(drawY))
        }
        XCopyArea(display, bitmap.pixmap, target, iconGC, 0, 0,
                  UInt32(drawWidth), UInt32(drawHeight), Int32(drawX), Int32(drawY))
        if bitmap.mask != 0 {
            XSetClipMask(display, iconGC, 0)
            XSetClipOrigin(display, iconGC, 0, 0)
        }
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

    private func updateClock() {
        let now = Date()
        clockText = clockFormatter.string(from: now)
        let date = dateFormatter.string(from: now)
        guard date != dateText else { return }
        dateText = date
        // The date changes once a day: measure it then, not on every repaint.
        clockWidth = measure { PanelControls.lcdClockWidth($0, time: clockText, date: date) } ?? clockWidth
    }

    /// Text metrics outside a paint pass (layout needs widths first).
    private func measure<T>(_ body: (OpaquePointer) -> T) -> T? {
        guard let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 1, 1) else { return nil }
        defer { cairo_surface_destroy(surface) }
        guard let context = cairo_create(surface) else { return nil }
        defer { cairo_destroy(context) }
        return body(context)
    }
}
