import CCairo
import CDEGeometry
import MotifGraphics
import MotifTheme

/// Panel widgets shared by the window manager's built-in front panel and
/// the standalone dtpanel: both draw them with these functions, so they
/// look identical.
public enum PanelControls {
    // MARK: Bar and buttons

    /// Background of the whole panel.
    public static func bar(_ context: OpaquePointer, _ rect: PixelRect, style: PanelStyle = .standard) {
        cairo_rectangle(context, Double(rect.x), Double(rect.y), Double(rect.width), Double(rect.height))
        CairoDrawing.verticalGradient(context, top: Double(rect.y), bottom: Double(rect.maxY), stops: style.barStops)
    }

    /// Task, launcher or workspace button. The label is centered, or starts
    /// after `leading` pixels (icon column), and is cut with an ellipsis so
    /// it never leaves the button; `trailing` is kept free for an arrow.
    public static func button(_ context: OpaquePointer, _ rect: PixelRect, label: String = "", active: Bool,
                              leading: Int = 0, trailing: Int = 0, centered: Bool = true,
                              style: PanelStyle = .standard) {
        guard rect.width > 2, rect.height > 2 else { return }
        let x = Double(rect.x)
        let y = Double(rect.y)
        let width = Double(rect.width)
        let height = Double(rect.height)
        CairoDrawing.roundedRectangle(context, x: x + 0.5, y: y + 0.5, width: width - 1, height: height - 1,
                                      radius: 3)
        CairoDrawing.verticalGradient(context, top: y, bottom: y + height,
                                      stops: active ? style.activeStops : style.buttonStops)
        CairoDrawing.roundedRectangle(context, x: x + 0.5, y: y + 0.5, width: width - 1, height: height - 1,
                                      radius: 3)
        cairo_set_line_width(context, 1)
        CairoDrawing.setSource(context, style.buttonBorder)
        cairo_stroke(context)
        guard !label.isEmpty else { return }

        CairoDrawing.font(context, style.fontFamily, size: style.fontSize, bold: active)
        let available = width - 8 - Double(leading + trailing)
        let text = fitted(context, label, width: available)
        guard !text.isEmpty else { return }
        let advance = CairoDrawing.extents(context, text).x_advance
        let slack = centered ? max(0, (available - advance) / 2) : 0
        let textX = (x + 4 + Double(leading) + slack).rounded()
        let baseline = (y + height / 2 + style.fontSize * 0.36).rounded()
        CairoDrawing.setSource(context, style.textShadow)
        CairoDrawing.showText(context, text, x: textX + 1, y: baseline + 1)
        CairoDrawing.setSource(context, style.text)
        CairoDrawing.showText(context, text, x: textX, y: baseline)
    }

    public enum ArrowDirection {
        case up, down, left, right
    }

    /// Small filled arrow centered at (`x`, `y`).
    public static func arrow(_ context: OpaquePointer, x: Double, y: Double, _ direction: ArrowDirection,
                             size: Double = 3.5, style: PanelStyle = .standard) {
        let points: [(Double, Double)]
        switch direction {
        case .up: points = [(-size, size / 2), (size, size / 2), (0, -size / 2)]
        case .down: points = [(-size, -size / 2), (size, -size / 2), (0, size / 2)]
        case .left: points = [(size / 2, -size), (size / 2, size), (-size / 2, 0)]
        case .right: points = [(-size / 2, -size), (-size / 2, size), (size / 2, 0)]
        }
        cairo_new_path(context)
        for point in points { cairo_line_to(context, x + point.0, y + point.1) }
        cairo_close_path(context)
        CairoDrawing.setSource(context, style.text)
        cairo_fill(context)
    }

    /// `text` cut to `width` with an ellipsis; where even that has no room
    /// the first letter alone.
    static func fitted(_ context: OpaquePointer, _ text: String, width: Double) -> String {
        let cut = CairoDrawing.fitted(context, text, width: width)
        guard cut.isEmpty else { return cut }
        let first = String(text.prefix(1))
        return CairoDrawing.extents(context, first).x_advance <= width ? first : ""
    }

    // MARK: Launch button

    /// Path of the Launch button: straight left edge, and a right edge that
    /// sweeps in an S from the top shoulder down to the bottom corner.
    public static func launchButtonPath(_ context: OpaquePointer, _ rect: PixelRect,
                                        style: LaunchButtonStyle = .standard) {
        let x = Double(rect.x)
        let y = Double(rect.y)
        let right = Double(rect.maxX)
        let bottom = Double(rect.maxY)
        let height = bottom - y
        let curve = style.curve
        cairo_new_path(context)
        cairo_move_to(context, x, y)
        cairo_line_to(context, right - curve, y)
        cairo_curve_to(context,
                       right - curve * 0.30, y,
                       right - curve * 0.62, y + height,
                       right, bottom)
        cairo_line_to(context, x, bottom)
        cairo_close_path(context)
    }

    /// Width the button needs for `content` plus the arrow and the curve.
    public static func launchButtonWidth(_ context: OpaquePointer, _ content: LaunchButtonContent,
                                         style: LaunchButtonStyle = .standard) -> Int {
        selectLaunchFont(context, style: style)
        let width = launchLogoWidth(content, style) + (content.label.map { CairoDrawing.extents(context, $0).x_advance } ?? 0)
        return Int((12 + width + 14 + style.curve * 0.8).rounded(.up))
    }

    /// The logo with the space after it.
    private static func launchLogoWidth(_ content: LaunchButtonContent, _ style: LaunchButtonStyle) -> Double {
        guard let logo = content.logo else { return 0 }
        return style.logoHeight * logo.aspectRatio + (content.label == nil ? 0 : style.logoGap)
    }

    public static func launchButton(_ context: OpaquePointer, _ rect: PixelRect, _ content: LaunchButtonContent,
                                    pressed: Bool, style: LaunchButtonStyle = .standard) {
        let y = Double(rect.y)
        let bottom = Double(rect.maxY)
        launchButtonPath(context, rect, style: style)
        let stops = pressed
            ? [GradientStop(0, style.pressedTop), GradientStop(1, style.pressedBottom)]
            : [GradientStop(0, style.top), GradientStop(0.48, style.middle), GradientStop(1, style.bottom)]
        if let gradient = ThemeCache.shared.verticalGradient(top: y, bottom: bottom, stops: stops) {
            cairo_set_source(context, gradient)
            cairo_fill_preserve(context)
        }
        // Gloss on the upper half, clipped to the button shape.
        if !pressed {
            cairo_save(context)
            cairo_clip_preserve(context)
            cairo_rectangle(context, Double(rect.x), y, Double(rect.width), (bottom - y) * 0.46)
            cairo_set_source_rgba(context, 1, 1, 1, 0.18)
            cairo_fill(context)
            cairo_restore(context)
        }
        cairo_set_line_width(context, 1)
        CairoDrawing.setSource(context, style.border)
        cairo_stroke(context)
        // Light inner edge along the top and the left.
        cairo_set_source_rgba(context, 1, 1, 1, pressed ? 0.12 : 0.45)
        cairo_move_to(context, Double(rect.x) + 0.5, bottom - 1)
        cairo_line_to(context, Double(rect.x) + 0.5, y + 1.5)
        cairo_line_to(context, Double(rect.maxX) - style.curve - 1, y + 1.5)
        cairo_stroke(context)

        selectLaunchFont(context, style: style)
        let shift = pressed ? 1.0 : 0
        let logoX = Double(rect.x) + 12 + shift
        if let logo = content.logo {
            let logoY = y + ((bottom - y - style.logoHeight) / 2).rounded() + shift
            logo.draw(context, x: logoX + 1, y: logoY + 1, height: style.logoHeight, color: style.textShadow)
            logo.draw(context, x: logoX, y: logoY, height: style.logoHeight, color: style.text)
        }
        let textX = logoX + launchLogoWidth(content, style)
        let baseline = (y + (bottom - y) / 2 + style.fontSize * 0.36).rounded() + shift
        var textWidth = 0.0
        if let label = content.label {
            textWidth = CairoDrawing.extents(context, label).x_advance
            CairoDrawing.setSource(context, style.textShadow)
            CairoDrawing.showText(context, label, x: textX + 1, y: baseline + 1)
        }
        CairoDrawing.setSource(context, style.text)
        if let label = content.label { CairoDrawing.showText(context, label, x: textX, y: baseline) }
        // Small up arrow: the menu opens upwards.
        let arrowX = textX + textWidth + 5
        let arrowY = baseline - style.fontSize * 0.30
        cairo_move_to(context, arrowX, arrowY + 2)
        cairo_line_to(context, arrowX + 6, arrowY + 2)
        cairo_line_to(context, arrowX + 3, arrowY - 2)
        cairo_close_path(context)
        cairo_fill(context)
    }

    private static func selectLaunchFont(_ context: OpaquePointer, style: LaunchButtonStyle) {
        style.fontFamily.withCString {
            cairo_select_font_face(context, $0, CAIRO_FONT_SLANT_ITALIC, CAIRO_FONT_WEIGHT_BOLD)
        }
        CairoDrawing.fontSize(context, style.fontSize)
    }

    // MARK: LCD clock

    /// Width needed by the clock for `time` and `date`.
    public static func lcdClockWidth(_ context: OpaquePointer, time: String, date: String,
                                     style: LCDClockStyle = .standard) -> Int {
        CairoDrawing.font(context, style.fontFamily, size: style.dateFontSize)
        let dateWidth = CairoDrawing.extents(context, date).x_advance
        return Int((max(SevenSegment.width(of: time), dateWidth) + 14).rounded(.up))
    }

    /// Time as a seven-segment read-out on the first line, the date below.
    public static func lcdClock(_ context: OpaquePointer, _ rect: PixelRect, time: String, date: String,
                                style: LCDClockStyle = .standard) {
        let x = Double(rect.x)
        let width = Double(rect.width)
        let height = Double(rect.height)
        CairoDrawing.roundedRectangle(context, x: x + 0.5, y: Double(rect.y) + 0.5, width: width - 1,
                                      height: height - 1, radius: 3)
        CairoDrawing.verticalGradient(context, top: Double(rect.y), bottom: Double(rect.maxY),
                                      stops: style.backgroundStops)
        CairoDrawing.roundedRectangle(context, x: x + 0.5, y: Double(rect.y) + 0.5, width: width - 1,
                                      height: height - 1, radius: 3)
        cairo_set_line_width(context, 1)
        CairoDrawing.setSource(context, style.border)
        cairo_stroke(context)
        let digitsWidth = SevenSegment.width(of: time)
        let originX = (x + (width - digitsWidth) / 2).rounded()
        let digitsTop = (Double(rect.y) + max(3, (height - SevenSegment.digitHeight - 14) / 2)).rounded()
        // Unlit segments first, faintly, like a real LCD panel.
        cairo_set_source_rgba(context, style.segment.red, style.segment.green, style.segment.blue,
                              style.unlitAlpha)
        SevenSegment.draw(String(time.map { $0 == ":" ? ":" : "8" }), in: context, x: originX, y: digitsTop)
        CairoDrawing.setSource(context, style.segment)
        SevenSegment.draw(time, in: context, x: originX, y: digitsTop)

        CairoDrawing.font(context, style.fontFamily, size: style.dateFontSize)
        let extents = CairoDrawing.extents(context, date)
        let dateX = (x + (width - extents.x_advance) / 2).rounded()
        let baseline = digitsTop + SevenSegment.digitHeight + 12
        CairoDrawing.setSource(context, style.dateShadow)
        CairoDrawing.showText(context, date, x: dateX + 1, y: baseline + 1)
        CairoDrawing.setSource(context, style.date)
        CairoDrawing.showText(context, date, x: dateX, y: baseline)
    }
}
