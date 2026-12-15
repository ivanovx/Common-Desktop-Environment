import CCairo
import CX11
import DtwmCore
import Foundation

final class FrontPanel {
    enum Control {
        case rootMenu
        case version
        case clock
        case workspace(Int)
    }

    private struct Button {
        let x: Int
        let width: Int
        let title: String
        let control: Control
        let active: Bool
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

    init(display: OpaquePointer, root: Window, visual: UnsafeMutablePointer<Visual>, screen: Int32) {
        self.display = display
        self.root = root
        self.visual = visual
        self.screen = screen
        let width = Int(XDisplayWidth(display, screen))
        let y = max(0, Int(XDisplayHeight(display, screen)) - height)
        var attributes = XSetWindowAttributes()
        attributes.override_redirect = 1
        window = XCreateWindow(
            display, root, 0, Int32(y), UInt32(width), UInt32(height), 0, 0, 2,
            visual, 1 << 9, &attributes
        )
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
        return buttons.first(where: { x >= $0.x && x < $0.x + $0.width })?.control
    }

    func close() {
        guard window != 0 else { return }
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
    }

    private func makeButtons(availableWidth: Int) -> [Button] {
        var result = [
            Button(x: 8, width: 76, title: "Menu", control: .rootMenu, active: false),
            Button(x: 90, width: 76, title: "About", control: .version, active: false),
        ]
        let clockWidth = 110
        let workspaceEnd = max(174, availableWidth - clockWidth - 14)
        var x = 172
        for index in workspaceNames.indices {
            let title = workspaceNames[index]
            let width = min(126, max(64, title.count * 8 + 22))
            guard x + width <= workspaceEnd else { break }
            result.append(Button(
                x: x, width: width, title: title,
                control: .workspace(index), active: index == currentWorkspace
            ))
            x += width + 4
        }
        result.append(Button(
            x: max(x + 4, availableWidth - clockWidth - 8), width: clockWidth,
            title: clockText, control: .clock, active: false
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
            cairo_move_to(context, x + max(6, (width - extents.width) / 2), 27)
            cairo_show_text(context, $0)
        }
    }

    private func updateClock() {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        clockText = formatter.string(from: Date())
    }
}
