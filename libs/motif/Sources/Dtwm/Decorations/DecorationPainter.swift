import CCairo
import DtwmCore
import MotifGraphics
import MotifTheme

/// Shape of the rounded top corners of a frame. The server clips the window
/// to it (SHAPE) and the painter strokes the frame edge along it.
enum FrameCorner {
    /// Pixels cut from each end of the first rows, top to bottom.
    static let insets = [5, 3, 2, 1, 1]
    static let radius = 6.0
}

/// Pure Cairo drawing of the glossy blue frame. No X calls; safe on workers.
enum DecorationPainter {
    private static let titleFont = "Trebuchet MS"
    private static let titleSize = 12.0

    static func paint(_ context: OpaquePointer, key: DecorationKey, includeTitle: Bool) {
        let palette = key.palette
        let w = Double(key.frameWidth)
        let h = Double(key.frameHeight)

        cairo_set_operator(context, CAIRO_OPERATOR_SOURCE)
        CairoDrawing.setSource(context, key.hasBorder ? palette.border : key.body)
        cairo_paint(context)
        cairo_set_operator(context, CAIRO_OPERATOR_OVER)

        if key.hasTitle && includeTitle {
            // The gloss covers the top border and the title bar as one band.
            cairo_rectangle(context, 0, 0, w, Double(key.clientY))
            CairoDrawing.verticalGradient(context, top: 0, bottom: Double(key.clientY), stops: palette.titleStops)
        }
        if key.hasBorder { drawEdges(context, key: key, width: w, height: h) }
        if key.hasTitle && includeTitle {
            let layout = FrameLayout(clientWidth: key.clientWidth, clientHeight: 1, metrics: key.metrics)
            drawTitle(context, key: key, layout: layout)
            for control in key.controls { drawControl(context, control, key: key, layout: layout) }
        }
    }

    /// One pixel bevel lines: light on the left, dark on the right and bottom.
    private static func drawEdges(_ context: OpaquePointer, key: DecorationKey, width w: Double, height h: Double) {
        let palette = key.palette
        let lines = min(2, key.metrics.border)
        let rounded = key.roundedCorners
        // Edges start below the corner arc, which is stroked separately.
        let top = rounded ? FrameCorner.radius : 0
        cairo_set_line_width(context, 1)
        for index in (0..<lines).reversed() {
            let inset = Double(index) + 0.5
            let light = index == 0 ? palette.lightOuter : palette.lightInner
            let dark = index == 0 ? palette.darkOuter : palette.darkInner
            CairoDrawing.setSource(context, light)
            cairo_move_to(context, inset, top)
            cairo_line_to(context, inset, h)
            cairo_stroke(context)
            CairoDrawing.setSource(context, dark)
            cairo_move_to(context, w - inset, top)
            cairo_line_to(context, w - inset, h - inset)
            cairo_line_to(context, inset, h - inset)
            cairo_stroke(context)
        }
        if rounded {
            let radius = FrameCorner.radius
            CairoDrawing.setSource(context, palette.lightOuter)
            cairo_arc(context, radius, radius, radius - 0.5, Double.pi, 1.5 * Double.pi)
            cairo_stroke(context)
            CairoDrawing.setSource(context, palette.darkInner)
            cairo_arc(context, w - radius, radius, radius - 0.5, -0.5 * Double.pi, 0)
            cairo_stroke(context)
        }
    }

    // MARK: Title

    private static func drawTitle(_ context: OpaquePointer, key: DecorationKey, layout: FrameLayout) {
        let metrics = key.metrics
        let top = Double(metrics.border)
        let left = Double(metrics.border) + 3
        let height = Double(metrics.titleHeight)
        let controlsLeft = key.controls.map { layout.controlRect($0).x }.min()
            ?? layout.frameWidth - metrics.border
        let right = Double(controlsLeft) - 5

        cairo_save(context)
        cairo_rectangle(context, left, 0, max(0, right - left), Double(key.clientY))
        cairo_clip(context)
        let iconY = (top + (height - Double(TitleIcon.size)) / 2).rounded(.down)
        if let icon = key.icon?.surface {
            cairo_set_source_surface(context, icon, left, iconY)
            cairo_paint(context)
        } else {
            drawDefaultIcon(context, x: left, y: iconY)
        }

        let textX = left + Double(TitleIcon.size) + 5
        CairoDrawing.font(context, titleFont, size: titleSize, bold: true)
        var font = cairo_font_extents_t()
        cairo_font_extents(context, &font)
        // Centered by font metrics, so every title shares one baseline.
        let baseline = (top + (height + font.ascent - font.descent) / 2).rounded()
        let text = fitted(context, key.title, width: right - textX)
        if let shadow = key.palette.titleShadow {
            CairoDrawing.setSource(context, shadow)
            CairoDrawing.showText(context, text, x: textX + 1, y: baseline + 1)
        }
        CairoDrawing.setSource(context, key.palette.titleText)
        CairoDrawing.showText(context, text, x: textX, y: baseline)
        cairo_restore(context)
    }

    /// `text`, shortened with an ellipsis when it is wider than `width`.
    private static func fitted(_ context: OpaquePointer, _ text: String, width: Double) -> String {
        guard width > 0 else { return "" }
        if CairoDrawing.extents(context, text).x_advance <= width { return text }
        let characters = Array(text)
        var low = 0
        var high = characters.count
        while low < high {
            let middle = (low + high + 1) / 2
            let candidate = String(characters[..<middle]) + "..."
            if CairoDrawing.extents(context, candidate).x_advance <= width { low = middle } else { high = middle - 1 }
        }
        return low == 0 ? "" : String(characters[..<low]) + "..."
    }

    /// Small blank window, for clients that do not provide an icon.
    private static func drawDefaultIcon(_ context: OpaquePointer, x: Double, y: Double) {
        func box(_ dx: Double, _ dy: Double, _ width: Double, _ height: Double, _ hex: UInt32) {
            CairoDrawing.setSource(context, RGBColor(hex: hex))
            cairo_rectangle(context, x + dx, y + dy, width, height)
            cairo_fill(context)
        }
        box(1, 2, 14, 12, 0x1C3F8F)
        box(2, 3, 12, 10, 0xFFFFFF)
        box(2, 3, 12, 3, 0x4C86EC)
        box(11, 4, 2, 1, 0xFFFFFF)
        box(4, 8, 8, 1, 0xA9BCDD)
        box(4, 10, 5, 1, 0xA9BCDD)
    }

    // MARK: Buttons

    private static func drawControl(_ context: OpaquePointer, _ control: FrameControl, key: DecorationKey,
                                    layout: FrameLayout) {
        let rect = layout.controlRect(control)
        let x = Double(rect.x)
        let y = Double(rect.y)
        let size = Double(rect.width)
        let pressed = key.pressed == control

        cairo_push_group(context)
        CairoDrawing.roundedRectangle(context, x: x, y: y, width: size, height: size, radius: 3)
        CairoDrawing.setSource(context, RGBColor(hex: 0xFFFFFF))
        cairo_fill(context)

        // Face lit from the top left corner.
        let face: [GradientStop]
        switch (control, pressed) {
        case (.close, false):
            face = [GradientStop(0, 0xF0A58C), GradientStop(0.35, 0xE4603B), GradientStop(0.75, 0xD93F16),
                    GradientStop(1, 0xB12C05)]
        case (.close, true):
            face = [GradientStop(0, 0x8E2206), GradientStop(0.6, 0xB0371A), GradientStop(1, 0xC4563A)]
        case (_, false):
            face = [GradientStop(0, 0x9DBBF8), GradientStop(0.35, 0x4B80F0), GradientStop(0.75, 0x2A62E4),
                    GradientStop(1, 0x1746C0)]
        case (_, true):
            face = [GradientStop(0, 0x0B2E86), GradientStop(0.6, 0x1B47B0), GradientStop(1, 0x3B68CE)]
        }
        if let gradient = cairo_pattern_create_linear(x + 1, y + 1, x + size - 1, y + size - 1) {
            for stop in face {
                cairo_pattern_add_color_stop_rgb(gradient, stop.offset,
                                                 stop.color.red, stop.color.green, stop.color.blue)
            }
            CairoDrawing.roundedRectangle(context, x: x + 1, y: y + 1, width: size - 2, height: size - 2, radius: 2)
            cairo_set_source(context, gradient)
            cairo_fill(context)
            cairo_pattern_destroy(gradient)
        }

        CairoDrawing.setSource(context, RGBColor(hex: pressed ? 0xC8D4F0 : 0xFFFFFF))
        let shift = pressed ? 1.0 : 0
        drawSymbol(context, control, maximized: key.maximized, x: x + shift, y: y + shift, size: size)
        cairo_pop_group_to_source(context)
        cairo_paint_with_alpha(context, key.palette.controlOpacity)
    }

    /// Symbols are designed on a 21 pixel button and aligned to whole pixels.
    private static func drawSymbol(_ context: OpaquePointer, _ control: FrameControl, maximized: Bool,
                                   x: Double, y: Double, size: Double) {
        func box(_ dx: Double, _ dy: Double, _ width: Double, _ height: Double) {
            cairo_rectangle(context, x + dx, y + dy, width, height)
        }
        /// Window outline with a thick title edge.
        func window(_ dx: Double, _ dy: Double, _ width: Double, _ height: Double, title: Double) {
            box(dx, dy, width, title)
            box(dx, dy + title, 1, height - title)
            box(dx + width - 1, dy + title, 1, height - title)
            box(dx + 1, dy + height - 1, width - 2, 1)
        }
        switch control {
        case .minimize:
            box(4, size - 8, 8, 3)
            cairo_fill(context)
        case .maximize where maximized:
            window(4, 9, 8, 8, title: 2)
            // The window behind: only the part the front one leaves visible.
            box(8, 4, 8, 2)
            box(8, 6, 1, 2)
            box(15, 6, 1, 6)
            box(13, 11, 2, 1)
            cairo_fill(context)
        case .maximize:
            window(4, 4, size - 8, size - 8, title: 3)
            cairo_fill(context)
        case .close:
            let near = 5.5
            let far = size - 5.5
            cairo_set_line_width(context, 2.4)
            cairo_move_to(context, x + near, y + near)
            cairo_line_to(context, x + far, y + far)
            cairo_move_to(context, x + far, y + near)
            cairo_line_to(context, x + near, y + far)
            cairo_stroke(context)
        }
    }
}
