import CCairo
import CDEGeometry
import MotifGraphics

/// The status glyphs of the panel applets, drawn as paths in the text color
/// of the panel (white with a dark shadow), so they need no icon theme and
/// stay sharp at any size. Each draws centered at (`x`, `y`) in a square
/// of `size` pixels.
public enum PanelGlyphs {
    /// Faded parts: unlit signal bars, the empty part of a battery.
    static let dim = 0.32

    /// Draws `body` once offset as the shadow, then in the text color.
    private static func shadowed(_ context: OpaquePointer, style: PanelStyle, _ body: (Double) -> Void) {
        cairo_save(context)
        cairo_translate(context, 1, 1)
        body(-1)
        cairo_restore(context)
        body(1)
        _ = style
    }

    private static func source(_ context: OpaquePointer, _ shadowPass: Double, style: PanelStyle, alpha: Double = 1) {
        let color = shadowPass < 0 ? style.textShadow : style.text
        cairo_set_source_rgba(context, color.red, color.green, color.blue, alpha * (shadowPass < 0 ? 0.8 : 1))
    }

    /// The wireless fan: `bars` of four lit; crossed out when off.
    public static func wireless(_ context: OpaquePointer, x: Double, y: Double, size: Double, bars: Int,
                                enabled: Bool, style: PanelStyle = .standard) {
        let bottom = y + size * 0.38
        let step = size * 0.21
        shadowed(context, style: style) { pass in
            cairo_set_line_width(context, size * 0.11)
            cairo_set_line_cap(context, CAIRO_LINE_CAP_ROUND)
            for ring in 1...3 {
                cairo_new_path(context)
                cairo_arc(context, x, bottom, step * Double(ring) + size * 0.06, -Double.pi * 0.77, -Double.pi * 0.23)
                source(context, pass, style: style, alpha: enabled && bars > ring ? 1 : dim)
                cairo_stroke(context)
            }
            cairo_new_path(context)
            cairo_arc(context, x, bottom, size * 0.075, 0, 2 * Double.pi)
            source(context, pass, style: style, alpha: enabled && bars > 0 ? 1 : dim)
            cairo_fill(context)
            if !enabled { slash(context, x: x, y: y, size: size, pass: pass, style: style) }
        }
    }

    /// The Bluetooth rune; crossed out when off.
    public static func bluetooth(_ context: OpaquePointer, x: Double, y: Double, size: Double, enabled: Bool,
                                 style: PanelStyle = .standard) {
        let h = size * 0.42, w = size * 0.2
        shadowed(context, style: style) { pass in
            cairo_new_path(context)
            cairo_set_line_width(context, size * 0.09)
            cairo_set_line_join(context, CAIRO_LINE_JOIN_ROUND)
            cairo_set_line_cap(context, CAIRO_LINE_CAP_ROUND)
            cairo_move_to(context, x - w, y - h / 2)
            cairo_line_to(context, x + w, y + h / 2)
            cairo_line_to(context, x, y + h)
            cairo_line_to(context, x, y - h)
            cairo_line_to(context, x + w, y - h / 2)
            cairo_line_to(context, x - w, y + h / 2)
            source(context, pass, style: style, alpha: enabled ? 1 : dim + 0.2)
            cairo_stroke(context)
            if !enabled { slash(context, x: x, y: y, size: size, pass: pass, style: style) }
        }
    }

    /// A speaker with `level` (0...3) waves; a cross when muted.
    public static func speaker(_ context: OpaquePointer, x: Double, y: Double, size: Double, level: Int,
                               muted: Bool, style: PanelStyle = .standard) {
        let left = x - size * 0.4
        shadowed(context, style: style) { pass in
            cairo_new_path(context)
            cairo_move_to(context, left, y - size * 0.12)
            cairo_line_to(context, left + size * 0.16, y - size * 0.12)
            cairo_line_to(context, left + size * 0.38, y - size * 0.32)
            cairo_line_to(context, left + size * 0.38, y + size * 0.32)
            cairo_line_to(context, left + size * 0.16, y + size * 0.12)
            cairo_line_to(context, left, y + size * 0.12)
            cairo_close_path(context)
            source(context, pass, style: style)
            cairo_fill(context)
            cairo_set_line_width(context, size * 0.08)
            cairo_set_line_cap(context, CAIRO_LINE_CAP_ROUND)
            if muted {
                let cx = x + size * 0.22, r = size * 0.13
                cairo_new_path(context)
                cairo_move_to(context, cx - r, y - r)
                cairo_line_to(context, cx + r, y + r)
                cairo_move_to(context, cx + r, y - r)
                cairo_line_to(context, cx - r, y + r)
                cairo_stroke(context)
                return
            }
            for wave in 1...3 {
                cairo_new_path(context)
                cairo_arc(context, left + size * 0.38, y, size * 0.13 * Double(wave), -Double.pi * 0.3, Double.pi * 0.3)
                source(context, pass, style: style, alpha: level >= wave ? 1 : dim)
                cairo_stroke(context)
            }
        }
    }

    /// A horizontal battery filled to `fraction`, with a bolt when charging.
    public static func battery(_ context: OpaquePointer, x: Double, y: Double, size: Double, fraction: Double,
                               charging: Bool, style: PanelStyle = .standard) {
        let width = size * 0.78, height = size * 0.42
        let left = x - width / 2 - size * 0.03, top = y - height / 2
        let low = fraction < 0.15 && !charging
        shadowed(context, style: style) { pass in
            cairo_set_line_width(context, size * 0.07)
            CairoDrawing.roundedRectangle(context, x: left, y: top, width: width, height: height, radius: size * 0.06)
            source(context, pass, style: style)
            cairo_stroke(context)
            cairo_rectangle(context, left + width, y - height * 0.22, size * 0.07, height * 0.44)
            cairo_fill(context)
            let inset = size * 0.08
            let inner = (width - inset * 2) * max(0, min(1, fraction))
            cairo_rectangle(context, left + inset, top + inset, inner, height - inset * 2)
            if low && pass > 0 {
                cairo_set_source_rgb(context, 1, 0.36, 0.25)
            } else {
                source(context, pass, style: style)
            }
            cairo_fill(context)
            if charging && pass > 0 {
                cairo_new_path(context)
                cairo_move_to(context, x + size * 0.04, top - size * 0.08)
                cairo_line_to(context, x - size * 0.12, y + size * 0.03)
                cairo_line_to(context, x, y + size * 0.03)
                cairo_line_to(context, x - size * 0.06, top + height + size * 0.08)
                cairo_line_to(context, x + size * 0.12, y - size * 0.04)
                cairo_line_to(context, x, y - size * 0.04)
                cairo_close_path(context)
                cairo_set_source_rgb(context, 1, 0.84, 0.2)
                cairo_fill_preserve(context)
                CairoDrawing.setSource(context, style.textShadow)
                cairo_set_line_width(context, 0.8)
                cairo_stroke(context)
            }
        }
    }

    private static func slash(_ context: OpaquePointer, x: Double, y: Double, size: Double, pass: Double,
                              style: PanelStyle) {
        cairo_new_path(context)
        cairo_set_line_width(context, size * 0.09)
        cairo_set_line_cap(context, CAIRO_LINE_CAP_ROUND)
        cairo_move_to(context, x - size * 0.36, y + size * 0.36)
        cairo_line_to(context, x + size * 0.36, y - size * 0.36)
        source(context, pass, style: style)
        cairo_stroke(context)
    }
}

public extension PanelControls {
    /// The cell of one applet: a sunken panel button with a glyph and an
    /// optional caption to its right.
    static func appletCell(_ context: OpaquePointer, _ rect: PixelRect, highlighted: Bool = false,
                           style: PanelStyle = .standard) {
        button(context, rect, active: !highlighted, style: style)
    }

    /// Text of an applet, centered vertically after `x`.
    static func appletText(_ context: OpaquePointer, _ text: String, x: Double, rect: PixelRect, bold: Bool = false,
                           size: Double? = nil, style: PanelStyle = .standard) {
        CairoDrawing.font(context, style.fontFamily, size: size ?? style.fontSize, bold: bold)
        let baseline = (Double(rect.y) + Double(rect.height) / 2 + (size ?? style.fontSize) * 0.36).rounded()
        CairoDrawing.setSource(context, style.textShadow)
        CairoDrawing.showText(context, text, x: x.rounded() + 1, y: baseline + 1)
        CairoDrawing.setSource(context, style.text)
        CairoDrawing.showText(context, text, x: x.rounded(), y: baseline)
    }

    /// Width of `text` in the applet font.
    static func appletTextWidth(_ context: OpaquePointer, _ text: String, bold: Bool = false, size: Double? = nil,
                                style: PanelStyle = .standard) -> Double {
        CairoDrawing.font(context, style.fontFamily, size: size ?? style.fontSize, bold: bold)
        return CairoDrawing.extents(context, text).x_advance
    }
}
