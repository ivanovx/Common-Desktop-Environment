import CCairo
import CX11

final class WorkspacePresenceDialog {
    enum Result {
        case cancel
        case apply(Set<Int>?)
        case pending
    }

    private let display: OpaquePointer
    private let root: Window
    private let visual: UnsafeMutablePointer<Visual>
    private let width = 300
    private let titleHeight = 28
    private let rowHeight = 24
    private let footerHeight = 48
    private var window: Window = 0
    private var title = ""
    private var names: [String] = []
    private var current = 0
    private var selected = Set<Int>()
    private var allSelected = false
    private var firstVisible = 0
    private var visibleRows = 1
    private var height = 0

    init(display: OpaquePointer, root: Window, visual: UnsafeMutablePointer<Visual>) {
        self.display = display
        self.root = root
        self.visual = visual
    }

    deinit { close() }

    var windowID: Window { window }

    func show(
        title: String,
        workspaces: [String],
        current: Int,
        selected: Set<Int>?,
        x: Int,
        y: Int,
        screenWidth: Int,
        screenHeight: Int
    ) {
        self.title = title
        names = workspaces
        self.current = current
        allSelected = selected == nil
        self.selected = selected ?? Set(workspaces.indices)
        let availableListHeight = max(1, screenHeight - 24 - titleHeight - footerHeight - 58)
        visibleRows = max(1, min(names.count, availableListHeight / rowHeight))
        height = titleHeight + 58 + visibleRows * rowHeight + footerHeight
        firstVisible = min(max(0, firstVisible), max(names.count - visibleRows, 0))

        if window == 0 {
            var attributes = XSetWindowAttributes()
            attributes.override_redirect = 1
            window = XCreateWindow(
                display, root, 0, 0, UInt32(width), UInt32(height), 0, 0, X11WindowClass.inputOutput,
                visual, 1 << 9, &attributes
            )
            XSelectInput(display, window, (1 << 2) | (1 << 15))
        } else {
            XResizeWindow(display, window, UInt32(width), UInt32(height))
        }
        let positionX = max(8, min(x, screenWidth - width - 8))
        let positionY = max(8, min(y, screenHeight - height - 8))
        XMoveWindow(display, window, Int32(positionX), Int32(positionY))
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

        let titleGradient = cairo_pattern_create_linear(0, 0, 0, Double(titleHeight))
        cairo_pattern_add_color_stop_rgb(titleGradient, 0, 0.50, 0.59, 0.69)
        cairo_pattern_add_color_stop_rgb(titleGradient, 1, 0.32, 0.42, 0.54)
        cairo_rectangle(context, 2, 2, Double(width - 4), Double(titleHeight))
        cairo_set_source(context, titleGradient)
        cairo_fill(context)
        cairo_pattern_destroy(titleGradient)

        cairo_select_font_face(context, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
        cairo_set_font_size(context, 12)
        cairo_set_source_rgb(context, 1, 1, 1)
        title.withCString {
            cairo_move_to(context, 10, 20)
            cairo_show_text(context, $0)
        }

        drawCheck(context, x: 14, y: 43, isSet: allSelected)
        cairo_select_font_face(context, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_NORMAL)
        cairo_set_font_size(context, 12)
        cairo_set_source_rgb(context, 0.14, 0.15, 0.16)
        "All workspaces".withCString {
            cairo_move_to(context, 34, 56)
            cairo_show_text(context, $0)
        }

        let listTop = titleHeight + 38
        for row in 0..<visibleRows {
            let index = firstVisible + row
            guard names.indices.contains(index) else { continue }
            let y = listTop + row * rowHeight
            if index == current {
                cairo_set_source_rgb(context, 0.87, 0.89, 0.91)
                cairo_rectangle(context, 8, Double(y), Double(width - 16), Double(rowHeight))
                cairo_fill(context)
            }
            drawCheck(context, x: 14, y: Double(y + 5), isSet: selected.contains(index))
            cairo_set_source_rgb(context, 0.14, 0.15, 0.16)
            cairo_save(context)
            cairo_rectangle(context, 34, Double(y), Double(width - 48), Double(rowHeight))
            cairo_clip(context)
            names[index].withCString {
                cairo_move_to(context, 34, Double(y + 16))
                cairo_show_text(context, $0)
            }
            cairo_restore(context)
        }

        let footerY = Double(height - footerHeight)
        cairo_set_source_rgb(context, 0.69, 0.71, 0.73)
        cairo_move_to(context, 8, footerY)
        cairo_line_to(context, Double(width - 8), footerY)
        cairo_stroke(context)
        drawButton(context, label: "Cancel", x: width - 178, y: height - 38, buttonWidth: 76)
        drawButton(context, label: "OK", x: width - 92, y: height - 38, buttonWidth: 76)
        cairo_surface_flush(surface)
    }

    func handleButton(button: UInt32, x: Int, y: Int) -> Result {
        if button == 4 {
            firstVisible = max(0, firstVisible - 1)
            render()
            return .pending
        }
        if button == 5 {
            firstVisible = min(max(names.count - visibleRows, 0), firstVisible + 1)
            render()
            return .pending
        }
        guard button == 1 else { return .pending }
        if y >= height - 42 {
            if x >= width - 100 { return .apply(allSelected ? nil : selected) }
            if x >= width - 190 { return .cancel }
        }
        if y >= 38, y < 62 {
            allSelected.toggle()
            selected = allSelected
                ? Set(names.indices)
                : Set(names.indices.contains(current) ? [current] : [])
            render()
            return .pending
        }
        let row = (y - (titleHeight + 38)) / rowHeight
        let index = firstVisible + row
        guard y >= titleHeight + 38, row >= 0, row < visibleRows, names.indices.contains(index) else {
            return .pending
        }
        if selected.contains(index) {
            selected.remove(index)
        } else {
            selected.insert(index)
        }
        allSelected = selected.count == names.count
        render()
        return .pending
    }

    func close() {
        guard window != 0 else { return }
        XDestroyWindow(display, window)
        window = 0
    }

    private func drawCheck(_ context: OpaquePointer, x: Double, y: Double, isSet: Bool) {
        cairo_set_source_rgb(context, 0.99, 0.99, 0.99)
        cairo_rectangle(context, x, y, 14, 14)
        cairo_fill_preserve(context)
        cairo_set_source_rgb(context, 0.42, 0.44, 0.46)
        cairo_set_line_width(context, 1)
        cairo_stroke(context)
        guard isSet else { return }
        cairo_set_source_rgb(context, 0.22, 0.32, 0.42)
        cairo_set_line_width(context, 2)
        cairo_move_to(context, x + 3, y + 7)
        cairo_line_to(context, x + 6, y + 10)
        cairo_line_to(context, x + 12, y + 3)
        cairo_stroke(context)
    }

    private func drawButton(_ context: OpaquePointer, label: String, x: Int, y: Int, buttonWidth: Int) {
        let gradient = cairo_pattern_create_linear(0, Double(y), 0, Double(y + 25))
        cairo_pattern_add_color_stop_rgb(gradient, 0, 0.98, 0.98, 0.98)
        cairo_pattern_add_color_stop_rgb(gradient, 1, 0.82, 0.84, 0.86)
        cairo_rectangle(context, Double(x), Double(y), Double(buttonWidth), 25)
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
            cairo_move_to(context, Double(x) + (Double(buttonWidth) - extents.width) / 2, Double(y + 16))
            cairo_show_text(context, $0)
        }
    }
}
