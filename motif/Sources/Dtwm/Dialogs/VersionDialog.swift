import CCairo
import CX11

final class VersionDialog {
    private let display: OpaquePointer
    private let root: Window
    private let visual: UnsafeMutablePointer<Visual>
    private let width = 360
    private let height = 152
    private(set) var window: Window = 0

    init(display: OpaquePointer, root: Window, visual: UnsafeMutablePointer<Visual>) {
        self.display = display
        self.root = root
        self.visual = visual
    }

    deinit { close() }

    func show(screenWidth: Int, screenHeight: Int) {
        if window == 0 {
            var attributes = XSetWindowAttributes()
            attributes.override_redirect = 1
            window = XCreateWindow(
                display, root, 0, 0, UInt32(width), UInt32(height), 0, 0, X11WindowClass.inputOutput,
                visual, 1 << 9, &attributes
            )
            XSelectInput(display, window, (1 << 2) | (1 << 15))
        }
        XMoveWindow(
            display, window,
            Int32(max(8, (screenWidth - width) / 2)),
            Int32(max(8, (screenHeight - height) / 2))
        )
        XMapRaised(display, window)
        render()
    }

    func render() {
        guard window != 0,
              let surface = cairo_xlib_surface_create(display, window, visual, Int32(width), Int32(height)),
              cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS,
              let context = cairo_create(surface) else { return }
        defer {
            cairo_destroy(context)
            cairo_surface_destroy(surface)
        }
        cairo_set_source_rgb(context, 0.91, 0.92, 0.93)
        cairo_paint(context)
        cairo_set_source_rgb(context, 0.99, 0.99, 0.99)
        cairo_rectangle(context, 1, 1, Double(width - 2), Double(height - 2))
        cairo_set_line_width(context, 2)
        cairo_stroke(context)
        let gradient = cairo_pattern_create_linear(0, 0, 0, 30)
        cairo_pattern_add_color_stop_rgb(gradient, 0, 0.50, 0.59, 0.69)
        cairo_pattern_add_color_stop_rgb(gradient, 1, 0.32, 0.42, 0.54)
        cairo_rectangle(context, 2, 2, Double(width - 4), 30)
        cairo_set_source(context, gradient)
        cairo_fill(context)
        cairo_pattern_destroy(gradient)
        cairo_select_font_face(context, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
        cairo_set_font_size(context, 12)
        cairo_set_source_rgb(context, 1, 1, 1)
        "About dtwm".withCString {
            cairo_move_to(context, 10, 21)
            cairo_show_text(context, $0)
        }
        cairo_set_source_rgb(context, 0.18, 0.25, 0.32)
        cairo_rectangle(context, 18, 50, 38, 38)
        cairo_fill(context)
        cairo_set_source_rgb(context, 0.91, 0.93, 0.95)
        cairo_rectangle(context, 22, 54, 30, 30)
        cairo_fill(context)
        cairo_select_font_face(context, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
        cairo_set_font_size(context, 15)
        cairo_set_source_rgb(context, 0.20, 0.31, 0.42)
        "dtwm".withCString {
            cairo_move_to(context, 66, 66)
            cairo_show_text(context, $0)
        }
        cairo_select_font_face(context, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_NORMAL)
        cairo_set_font_size(context, 11)
        cairo_set_source_rgb(context, 0.18, 0.19, 0.20)
        "Motif Window Manager 2.3.4 Release".withCString {
            cairo_move_to(context, 66, 84)
            cairo_show_text(context, $0)
        }
        drawCloseButton(context)
        cairo_surface_flush(surface)
    }

    func handleButton(x: Int, y: Int) -> Bool {
        guard window != 0 else { return false }
        if y >= height - 46 { close(); return true }
        return true
    }

    func close() {
        guard window != 0 else { return }
        XDestroyWindow(display, window)
        window = 0
    }

    private func drawCloseButton(_ context: OpaquePointer) {
        let x = width - 92
        let y = height - 36
        let gradient = cairo_pattern_create_linear(0, Double(y), 0, Double(y + 25))
        cairo_pattern_add_color_stop_rgb(gradient, 0, 0.98, 0.98, 0.98)
        cairo_pattern_add_color_stop_rgb(gradient, 1, 0.82, 0.84, 0.86)
        cairo_rectangle(context, Double(x), Double(y), 76, 25)
        cairo_set_source(context, gradient)
        cairo_fill_preserve(context)
        cairo_pattern_destroy(gradient)
        cairo_set_source_rgb(context, 0.44, 0.46, 0.48)
        cairo_set_line_width(context, 1)
        cairo_stroke(context)
        cairo_select_font_face(context, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
        cairo_set_font_size(context, 11)
        cairo_set_source_rgb(context, 0.16, 0.17, 0.18)
        "Close".withCString {
            cairo_move_to(context, Double(x + 24), Double(y + 16))
            cairo_show_text(context, $0)
        }
    }
}
