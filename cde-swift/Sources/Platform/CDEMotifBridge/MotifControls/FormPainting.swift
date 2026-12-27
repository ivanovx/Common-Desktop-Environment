import CCairo
import CDEGeometry
import MotifGraphics
import MotifTheme

/// Painters of the controls of a form: toggles with a label, sliders,
/// lists with a scroll bar, boxes with a title.
extension Controls {
    public enum ToggleKind: Sendable { case check, radio }

    /// A check box or a radio button with its label to the right.
    public static func toggle(_ context: OpaquePointer, _ rect: PixelRect, _ kind: ToggleKind, label: String, isOn: Bool,
                              enabled: Bool = true, focused: Bool = false, style: ControlStyle = .standard) {
        let x = Double(rect.x) + 2.5, y = Double(rect.y + (rect.height - 14) / 2) + 0.5
        var style = style
        if !enabled {
            style.checkMark = style.disabledText
            style.checkBorder = style.disabledText
            style.text = style.disabledText
        }
        switch kind {
        case .check: checkBox(context, x: x, y: y, checked: isOn, style: style)
        case .radio:
            cairo_new_path(context)
            cairo_arc(context, x + 7, y + 7, 7, 0, 2 * .pi)
            CairoDrawing.setSource(context, style.checkFill)
            cairo_fill_preserve(context)
            CairoDrawing.setSource(context, style.checkBorder)
            cairo_set_line_width(context, 1)
            cairo_stroke(context)
            if isOn {
                cairo_arc(context, x + 7, y + 7, 3.5, 0, 2 * .pi)
                CairoDrawing.setSource(context, style.checkMark)
                cairo_fill(context)
            }
        }
        CairoDrawing.font(context, style.fontFamily, size: 12)
        let text = PanelControls.fitted(context, label, width: Double(rect.width - 24))
        CairoDrawing.setSource(context, style.text)
        CairoDrawing.showText(context, text, x: Double(rect.x + 23), y: Double(rect.y + rect.height / 2) + 4.5)
        if focused {
            let width = Int(CairoDrawing.extents(context, text).x_advance.rounded(.up))
            focusRing(context, PixelRect(x: rect.x + 20, y: rect.y + 1, width: width + 6, height: rect.height - 2), style: style)
        }
    }

    /// The dotted line around the control with the keyboard focus.
    public static func focusRing(_ context: OpaquePointer, _ rect: PixelRect, style: ControlStyle = .standard) {
        cairo_save(context)
        var dashes = [2.0, 2.0]
        cairo_set_dash(context, &dashes, 2, 0)
        cairo_set_line_width(context, 1)
        CairoDrawing.setSource(context, style.focus)
        cairo_rectangle(context, Double(rect.x) + 0.5, Double(rect.y) + 0.5, Double(rect.width - 1), Double(rect.height - 1))
        cairo_stroke(context)
        cairo_restore(context)
    }

    /// Sunken trough and raised thumb of a slider.
    public static func slider(_ context: OpaquePointer, track: PixelRect, thumb: PixelRect, enabled: Bool = true,
                              focused: Bool = false, style: ControlStyle = .standard) {
        let trough = track.insetBy(0, max(0, (track.height - 8) / 2))
        outline(context, trough, fill: style.rowHighlight, border: style.divider)
        if enabled {
            CairoDrawing.fill(context, PixelRect(x: trough.x + 1, y: trough.y + 1, width: max(0, thumb.x - trough.x),
                                                 height: trough.height - 2), style.menuSelection)
        }
        raised(context, thumb, enabled: enabled, style: style)
        // A groove in the middle, as XmScale has.
        let middle = Double(thumb.x + thumb.width / 2) + 0.5
        CairoDrawing.setSource(context, enabled ? style.buttonBorder : style.disabledText)
        cairo_move_to(context, middle, Double(thumb.y + 4))
        cairo_line_to(context, middle, Double(thumb.maxY - 4))
        cairo_stroke(context)
        if focused { focusRing(context, track.insetBy(-3, -3), style: style) }
    }

    public static func scrollBar(_ context: OpaquePointer, _ bar: PixelRect, thumb: PixelRect?, enabled: Bool = true,
                                 style: ControlStyle = .standard) {
        outline(context, bar, fill: style.rowHighlight, border: style.divider)
        if let thumb { raised(context, thumb, enabled: enabled, style: style) }
    }

    /// Etched box with a title in its upper line (XmFrame).
    public static func groupBox(_ context: OpaquePointer, _ rect: PixelRect, title: String, style: ControlStyle = .standard) {
        CairoDrawing.setSource(context, style.divider)
        cairo_set_line_width(context, 1)
        cairo_rectangle(context, Double(rect.x) + 0.5, Double(rect.y) + 7.5, Double(rect.width - 1), Double(rect.height - 8))
        cairo_stroke(context)
        guard !title.isEmpty else { return }
        CairoDrawing.font(context, style.fontFamily, size: 12, bold: true)
        let width = Int(CairoDrawing.extents(context, title).x_advance.rounded(.up))
        CairoDrawing.fill(context, PixelRect(x: rect.x + 8, y: rect.y, width: width + 8, height: 16), style.windowBackground)
        CairoDrawing.setSource(context, style.text)
        CairoDrawing.showText(context, title, x: Double(rect.x + 12), y: Double(rect.y + 12))
    }

    /// A colour with a border; the chosen one has a thick frame around it.
    public static func swatch(_ context: OpaquePointer, _ rect: PixelRect, color: RGBColor, selected: Bool = false,
                              style: ControlStyle = .standard) {
        outline(context, rect.insetBy(3, 3), fill: color, border: style.buttonBorder)
        guard selected else { return }
        CairoDrawing.setSource(context, style.text)
        cairo_set_line_width(context, 2)
        cairo_rectangle(context, Double(rect.x + 1), Double(rect.y + 1), Double(rect.width - 2), Double(rect.height - 2))
        cairo_stroke(context)
    }

    public struct ListMetrics: Sendable {
        public static let rowHeight = 18, barWidth = 14
    }

    /// The visible rows of a list, and its scroll bar when one is needed.
    public static func list(_ context: OpaquePointer, _ rect: PixelRect, _ model: ListModel, enabled: Bool = true,
                            focused: Bool = false, style: ControlStyle = .standard) {
        outline(context, rect, fill: style.fieldFill, border: style.fieldBorder)
        let bar = listBar(rect), thumb = model.thumb(in: bar)
        let width = thumb == nil ? rect.width - 2 : rect.width - 2 - ListMetrics.barWidth
        cairo_save(context)
        cairo_rectangle(context, Double(rect.x + 1), Double(rect.y + 1), Double(width), Double(rect.height - 2))
        cairo_clip(context)
        for row in model.top..<min(model.items.count, model.top + model.visibleRows) {
            let line = PixelRect(x: rect.x + 1, y: rect.y + 2 + (row - model.top) * ListMetrics.rowHeight, width: width,
                                 height: ListMetrics.rowHeight)
            let isSelected = model.selected.contains(row)
            if isSelected { CairoDrawing.fill(context, line, enabled ? style.menuSelection : style.disabledText) }
            CairoDrawing.font(context, style.fontFamily, size: 12)
            let text = PanelControls.fitted(context, model.items[row], width: Double(width - 12))
            CairoDrawing.setSource(context, isSelected ? style.menuSelectedText : enabled ? style.listText : style.disabledText)
            CairoDrawing.showText(context, text, x: Double(line.x + 6), y: Double(line.y + 13))
            if focused, row == model.cursor {
                var ring = style
                if isSelected { ring.focus = style.menuSelectedText }
                focusRing(context, line.insetBy(1, 1), style: ring)
            }
        }
        cairo_restore(context)
        if thumb != nil { scrollBar(context, bar, thumb: thumb, enabled: enabled, style: style) }
    }

    static func listBar(_ rect: PixelRect) -> PixelRect {
        PixelRect(x: rect.maxX - 1 - ListMetrics.barWidth, y: rect.y + 1, width: ListMetrics.barWidth, height: rect.height - 2)
    }

    private static func outline(_ context: OpaquePointer, _ rect: PixelRect, fill: RGBColor, border: RGBColor) {
        guard rect.width > 1, rect.height > 1 else { return }
        cairo_rectangle(context, Double(rect.x) + 0.5, Double(rect.y) + 0.5, Double(rect.width - 1), Double(rect.height - 1))
        CairoDrawing.setSource(context, fill)
        cairo_fill_preserve(context)
        CairoDrawing.setSource(context, border)
        cairo_set_line_width(context, 1)
        cairo_stroke(context)
    }

    private static func raised(_ context: OpaquePointer, _ rect: PixelRect, enabled: Bool, style: ControlStyle) {
        cairo_rectangle(context, Double(rect.x) + 0.5, Double(rect.y) + 0.5, Double(rect.width - 1), Double(rect.height - 1))
        CairoDrawing.verticalGradient(context, top: Double(rect.y), bottom: Double(rect.maxY), from: style.buttonTop,
                                      to: style.buttonBottom, preserve: true)
        CairoDrawing.setSource(context, enabled ? style.buttonBorder : style.disabledText)
        cairo_set_line_width(context, 1)
        cairo_stroke(context)
    }
}
