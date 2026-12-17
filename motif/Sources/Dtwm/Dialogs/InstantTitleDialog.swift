import CCairo
import CX11
import Foundation

final class InstantTitleDialog {
    enum Result {
        case cancel
        case save(String)
        case pending
    }

    private let display: OpaquePointer
    private let root: Window
    private let visual: UnsafeMutablePointer<Visual>
    private let width = 360
    private let height = 142
    private var window: Window = 0
    private var value = ""
    private var keyboardGrabbed = false

    init(display: OpaquePointer, root: Window, visual: UnsafeMutablePointer<Visual>) {
        self.display = display
        self.root = root
        self.visual = visual
    }

    deinit { close() }

    var windowID: Window { window }

    func show(value: String, x: Int, y: Int, screenWidth: Int, screenHeight: Int) {
        self.value = value
        if window == 0 {
            var attributes = XSetWindowAttributes()
            attributes.override_redirect = 1
            window = XCreateWindow(
                display, root, 0, 0, UInt32(width), UInt32(height), 0, 0, X11WindowClass.inputOutput,
                visual, 1 << 9, &attributes
            )
            XSelectInput(display, window, (1 << 0) | (1 << 2) | (1 << 15))
        }
        let positionX = max(8, min(x, screenWidth - width - 8))
        let positionY = max(8, min(y, screenHeight - height - 8))
        XMoveWindow(display, window, Int32(positionX), Int32(positionY))
        XMapRaised(display, window)
        keyboardGrabbed = XGrabKeyboard(display, window, 0, 1, 1, 0) == 0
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
        let gradient = cairo_pattern_create_linear(0, 0, 0, 28)
        cairo_pattern_add_color_stop_rgb(gradient, 0, 0.50, 0.59, 0.69)
        cairo_pattern_add_color_stop_rgb(gradient, 1, 0.32, 0.42, 0.54)
        cairo_rectangle(context, 2, 2, Double(width - 4), 28)
        cairo_set_source(context, gradient)
        cairo_fill(context)
        cairo_pattern_destroy(gradient)
        cairo_select_font_face(context, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
        cairo_set_font_size(context, 12)
        cairo_set_source_rgb(context, 1, 1, 1)
        "Rename window".withCString {
            cairo_move_to(context, 10, 20)
            cairo_show_text(context, $0)
        }
        cairo_select_font_face(context, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_NORMAL)
        cairo_set_font_size(context, 11)
        cairo_set_source_rgb(context, 0.16, 0.17, 0.18)
        "Window title:".withCString {
            cairo_move_to(context, 12, 51)
            cairo_show_text(context, $0)
        }
        cairo_set_source_rgb(context, 0.99, 0.99, 0.99)
        cairo_rectangle(context, 12, 58, Double(width - 24), 30)
        cairo_fill_preserve(context)
        cairo_set_source_rgb(context, 0.40, 0.43, 0.46)
        cairo_set_line_width(context, 1)
        cairo_stroke(context)
        cairo_save(context)
        cairo_rectangle(context, 18, 59, Double(width - 36), 28)
        cairo_clip(context)
        cairo_set_source_rgb(context, 0.13, 0.14, 0.15)
        value.withCString {
            cairo_move_to(context, 19, 78)
            cairo_show_text(context, $0)
        }
        var extents = cairo_text_extents_t()
        value.withCString { cairo_text_extents(context, $0, &extents) }
        cairo_set_source_rgb(context, 0.20, 0.31, 0.42)
        cairo_set_line_width(context, 1)
        cairo_move_to(context, min(19 + extents.x_advance, Double(width - 19)), 62)
        cairo_line_to(context, min(19 + extents.x_advance, Double(width - 19)), 84)
        cairo_stroke(context)
        cairo_restore(context)
        drawButton(context, label: "Cancel", x: width - 178)
        drawButton(context, label: "OK", x: width - 92)
        cairo_surface_flush(surface)
    }

    func handleKey(_ event: XKeyEvent) -> Result {
        var eventCopy = event
        var keySym: KeySym = 0
        var bytes = [CChar](repeating: 0, count: 64)
        let count = bytes.withUnsafeMutableBufferPointer {
            XLookupString(&eventCopy, $0.baseAddress, Int32($0.count), &keySym, nil)
        }
        switch UInt64(keySym) {
        case 0xff0d, 0xff8d: return .save(value.trimmingCharacters(in: .whitespacesAndNewlines))
        case 0xff1b: return .cancel
        case 0xff08, 0xffff:
            if !value.isEmpty { value.removeLast() }
            render()
            return .pending
        default:
            guard count > 0 else { return .pending }
            let input = String(decoding: bytes.prefix(Int(count)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if !input.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
                value.append(input)
                render()
            }
            return .pending
        }
    }

    func handleButton(x: Int, y: Int) -> Result {
        guard y >= height - 46 else { return .pending }
        if x >= width - 100 { return .save(value.trimmingCharacters(in: .whitespacesAndNewlines)) }
        if x >= width - 190 { return .cancel }
        return .pending
    }

    func close() {
        guard window != 0 else { return }
        if keyboardGrabbed {
            XUngrabKeyboard(display, 0)
            keyboardGrabbed = false
        }
        XDestroyWindow(display, window)
        window = 0
    }

    private func drawButton(_ context: OpaquePointer, label: String, x: Int) {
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
        var extents = cairo_text_extents_t()
        label.withCString { cairo_text_extents(context, $0, &extents) }
        cairo_set_source_rgb(context, 0.16, 0.17, 0.18)
        label.withCString {
            cairo_move_to(context, Double(x) + (76 - extents.width) / 2, Double(y + 16))
            cairo_show_text(context, $0)
        }
    }
}
