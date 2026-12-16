import CCairo
import CX11

final class FeedbackWindow {
    private let display: OpaquePointer
    private let root: Window
    private let visual: UnsafeMutablePointer<Visual>
    private var window: Window = 0
    private let width = 170
    private let height = 46

    init(display: OpaquePointer, root: Window, visual: UnsafeMutablePointer<Visual>) {
        self.display = display
        self.root = root
        self.visual = visual
    }

    deinit { close() }

    func show(x: Int, y: Int, width: Int, height: Int, screenWidth: Int, screenHeight: Int) {
        let positionX = max(8, min(x, screenWidth - self.width - 8))
        let positionY = max(8, min(y, screenHeight - self.height - 8))
        if window == 0 {
            var attributes = XSetWindowAttributes()
            attributes.override_redirect = 1
            window = XCreateWindow(
                display,
                root,
                Int32(positionX),
                Int32(positionY),
                UInt32(self.width),
                UInt32(self.height),
                0,
                0,
                X11WindowClass.inputOutput,
                visual,
                1 << 9,
                &attributes
            )
        } else {
            XMoveWindow(display, window, Int32(positionX), Int32(positionY))
        }
        XMapRaised(display, window)
        render(position: "\(x),\(y)", size: "\(width)x\(height)")
    }

    func hide() {
        guard window != 0 else { return }
        XUnmapWindow(display, window)
    }

    func close() {
        guard window != 0 else { return }
        XDestroyWindow(display, window)
        window = 0
    }

    private func render(position: String, size: String) {
        guard let surface = cairo_xlib_surface_create(display, window, visual, Int32(width), Int32(height)),
              cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS,
              let context = cairo_create(surface) else { return }
        defer {
            cairo_destroy(context)
            cairo_surface_destroy(surface)
        }
        cairo_set_source_rgb(context, 0.88, 0.89, 0.90)
        cairo_rectangle(context, 0, 0, Double(width), Double(height))
        cairo_fill(context)
        cairo_set_source_rgb(context, 0.99, 0.99, 0.99)
        cairo_move_to(context, 1, Double(height - 1))
        cairo_line_to(context, 1, 1)
        cairo_line_to(context, Double(width - 1), 1)
        cairo_stroke(context)
        cairo_set_source_rgb(context, 0.35, 0.38, 0.41)
        cairo_move_to(context, Double(width - 1), 1)
        cairo_line_to(context, Double(width - 1), Double(height - 1))
        cairo_line_to(context, 1, Double(height - 1))
        cairo_stroke(context)
        cairo_select_font_face(context, "Monospace", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
        cairo_set_font_size(context, 12)
        cairo_set_source_rgb(context, 0.14, 0.15, 0.16)
        position.withCString {
            cairo_move_to(context, 12, 19)
            cairo_show_text(context, $0)
        }
        size.withCString {
            cairo_move_to(context, 92, 19)
            cairo_show_text(context, $0)
        }
        cairo_set_source_rgb(context, 0.30, 0.32, 0.34)
        "position               size".withCString {
            cairo_move_to(context, 12, 36)
            cairo_show_text(context, $0)
        }
        cairo_surface_flush(surface)
    }
}
