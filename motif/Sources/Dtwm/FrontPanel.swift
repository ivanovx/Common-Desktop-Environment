import CCairo
import CX11
import DtPanelCore
import DtwmCore
import Foundation

final class FrontPanel {
    enum Control {
        case rootMenu
        case version
        case clock
        case workspace(Int)
        case launch(String)
        case subpanel([ControlSpec])
        case none
    }

    private struct Button {
        let x: Int
        let width: Int
        let title: String
        let control: Control
        let active: Bool
        let iconPath: String?
        let subpanel: [ControlSpec]?
        let controlSpec: ControlSpec?
        let identity: String
    }

    let window: Window
    let height = 46
    private let display: OpaquePointer
    private let root: Window
    private let visual: UnsafeMutablePointer<Visual>
    private let screen: Int32
    private var workspaceNames: [String] = []
    private var currentWorkspace = 0
    private var buttons: [Button] = []
    private var clockText = ""
    private let controller: FrontPanelController
    private let iconLocator: IconLocator
    private let bitmapCache: IconBitmapCache
    private let iconGC: GC?
    private var popupWindow: Window = 0
    private var popupButtons: [Button] = []
    private var popupWidth = 0
    private var popupHeight = 0

    init(display: OpaquePointer, root: Window, visual: UnsafeMutablePointer<Visual>, screen: Int32) {
        self.display = display
        self.root = root
        self.visual = visual
        self.screen = screen
        let loader = FpLoader()
        controller = FrontPanelController(loader: loader)
        iconLocator = IconLocator(directories: loader.iconDirectories())
        let width = Int(XDisplayWidth(display, screen))
        let y = max(0, Int(XDisplayHeight(display, screen)) - height)
        var attributes = XSetWindowAttributes()
        attributes.override_redirect = 1
        window = XCreateWindow(
            display, root, 0, Int32(y), UInt32(width), UInt32(height), 0, 0, 2,
            visual, 1 << 9, &attributes
        )
        bitmapCache = IconBitmapCache(display: display, root: root, screen: screen, bitmapDirectory: nil)
        iconGC = XCreateGC(display, window, 0, nil)
        XSelectInput(display, window, (1 << 2) | (1 << 15) | (1 << 17))
    }

    func show(workspaces: [String], current: Int) {
        workspaceNames = workspaces
        currentWorkspace = current
        updateClock()
        XMapRaised(display, window)
        render()
    }

    func update(workspaces: [String], current: Int) {
        workspaceNames = workspaces
        currentWorkspace = current
        render()
    }

    func tick() {
        let old = clockText
        updateClock()
        if old != clockText { render() }
    }

    func control(at x: Int, y: Int) -> Control? {
        guard y >= 0, y < height else { return nil }
        guard let button = buttons.first(where: { x >= $0.x && x < $0.x + $0.width }) else {
            return nil
        }
        if let subpanel = button.subpanel, x >= button.x + button.width - 16 {
            return .subpanel(subpanel)
        }
        if let controlSpec = button.controlSpec {
            guard let command = controller.pushCommand(
                for: controlSpec, identity: button.identity
            ) else { return .none }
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
            ) else { return .none }
            closeSubpanel()
            return .launch(command)
        }
        closeSubpanel()
        return button.control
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
            let iconPath = control.icon.flatMap {
                iconLocator.path(for: $0, resolution: .matchDisplay)
            }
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
            1, 0, 2, visual, 1 << 9, &attributes
        )
        XSelectInput(display, popupWindow, (1 << 2) | (1 << 15) | (1 << 17))
        XMapRaised(display, popupWindow)
        renderSubpanel()
    }

    func render(_ candidate: Window) -> Bool {
        if candidate == window {
            render()
            return true
        }
        if candidate == popupWindow {
            renderSubpanel()
            return true
        }
        return false
    }

    func close() {
        guard window != 0 else { return }
        closeSubpanel()
        if let iconGC { XFreeGC(display, iconGC) }
        XDestroyWindow(display, window)
    }

    func render() {
        let width = Int(XDisplayWidth(display, screen))
        guard let surface = cairo_xlib_surface_create(display, window, visual, Int32(width), Int32(height)),
              cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS,
              let context = cairo_create(surface) else { return }
        defer {
            cairo_destroy(context)
            cairo_surface_destroy(surface)
        }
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

        buttons = makeButtons(availableWidth: width)
        for button in buttons { draw(button, in: context) }
        cairo_surface_flush(surface)
        for button in buttons {
            drawIcon(button, in: window, x: button.x + 5, y: 13, size: 20)
        }
        XFlush(display)
    }

    private func makeButtons(availableWidth: Int) -> [Button] {
        var result = [
            Button(x: 8, width: 76, title: "Menu", control: .rootMenu, active: false,
                   iconPath: nil, subpanel: nil, controlSpec: nil, identity: "menu"),
            Button(x: 90, width: 76, title: "About", control: .version, active: false,
                   iconPath: nil, subpanel: nil, controlSpec: nil, identity: "about"),
        ]
        let clockWidth = 110
        var x = 172
        let workspaceEnd = max(174, availableWidth - clockWidth - 14)
        for box in controller.configuration?.boxes ?? [] where !box.spec.delete {
            for node in box.controls where !node.control.delete {
                guard node.control.pushAction != nil || node.subpanel != nil else { continue }
                let width = 76
                guard x + width <= workspaceEnd else { break }
                let title = node.control.label
                    ?? node.control.pushAction.flatMap { controller.label(for: $0) }
                    ?? node.control.name
                result.append(Button(
                    x: x, width: width, title: title,
                    control: .none, active: false,
                    iconPath: node.control.icon.flatMap {
                        iconLocator.path(for: $0, resolution: .matchDisplay)
                    },
                    subpanel: node.subpanel?.controls,
                    controlSpec: node.control,
                    identity: "main:\(box.spec.name):\(node.control.name)"
                ))
                x += width + 4
            }
        }
        for index in workspaceNames.indices {
            let title = workspaceNames[index]
            let width = min(126, max(64, title.count * 8 + 22))
            guard x + width <= workspaceEnd else { break }
            result.append(Button(
                x: x, width: width, title: title,
                control: .workspace(index), active: index == currentWorkspace,
                iconPath: nil, subpanel: nil, controlSpec: nil, identity: "workspace:\(index)"
            ))
            x += width + 4
        }
        result.append(Button(
            x: max(x + 4, availableWidth - clockWidth - 8), width: clockWidth,
            title: clockText, control: .clock, active: false,
            iconPath: nil, subpanel: nil, controlSpec: nil, identity: "clock"
        ))
        return result
    }

    private func draw(_ button: Button, in context: OpaquePointer) {
        let x = Double(button.x)
        let y = 7.0
        let width = Double(button.width)
        let height = 32.0
        let top = button.active ? RGBColor(hex: 0x637D98) : RGBColor(hex: 0xF0F1F2)
        let bottom = button.active ? RGBColor(hex: 0x405A75) : RGBColor(hex: 0xC5C8CB)
        let gradient = cairo_pattern_create_linear(0, y, 0, y + height)
        cairo_pattern_add_color_stop_rgb(gradient, 0, top.red, top.green, top.blue)
        cairo_pattern_add_color_stop_rgb(gradient, 1, bottom.red, bottom.green, bottom.blue)
        cairo_rectangle(context, x, y, width, height)
        cairo_set_source(context, gradient)
        cairo_fill_preserve(context)
        cairo_pattern_destroy(gradient)
        cairo_set_source_rgb(context, 0.38, 0.41, 0.44)
        cairo_set_line_width(context, 1)
        cairo_stroke(context)
        cairo_select_font_face(context, "Sans", CAIRO_FONT_SLANT_NORMAL,
                               button.active ? CAIRO_FONT_WEIGHT_BOLD : CAIRO_FONT_WEIGHT_NORMAL)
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
            cairo_move_to(context, x + max(button.iconPath == nil ? 6 : 28, (width - extents.width) / 2), 27)
            cairo_show_text(context, $0)
        }
        if button.subpanel != nil {
            cairo_move_to(context, x + width - 12, 17)
            cairo_line_to(context, x + width - 5, 17)
            cairo_line_to(context, x + width - 8.5, 23)
            cairo_close_path(context)
            cairo_fill(context)
        }
    }

    private func renderSubpanel() {
        guard popupWindow != 0,
              let surface = cairo_xlib_surface_create(display, popupWindow, visual,
                                                       Int32(popupWidth), Int32(popupHeight)),
              cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS,
              let context = cairo_create(surface) else { return }
        defer {
            cairo_destroy(context)
            cairo_surface_destroy(surface)
        }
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
            cairo_select_font_face(context, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_NORMAL)
            cairo_set_font_size(context, 11)
            cairo_set_source_rgb(context, 0.12, 0.13, 0.14)
            button.title.withCString {
                cairo_move_to(context, 34, y + 19)
                cairo_show_text(context, $0)
            }
        }
        cairo_surface_flush(surface)
        for (index, button) in popupButtons.enumerated() {
            drawIcon(button, in: popupWindow, x: 8, y: index * 32 + 7, size: 18)
        }
        XFlush(display)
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

    private func updateClock() {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        clockText = formatter.string(from: Date())
    }
}
