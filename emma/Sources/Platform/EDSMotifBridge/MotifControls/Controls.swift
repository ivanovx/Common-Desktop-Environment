import CCairo
import EDSGeometry
import MotifGraphics
import MotifTheme

/// Stateless painters of the standard controls. Each draws one control in
/// the given rectangle of a Cairo context, so a widget can repaint a single
/// control (damage-limited) without redrawing its whole window.
public enum Controls {
    // MARK: Dialog chrome

    /// Background, raised outer edge and the title band of a dialog.
    public static func dialogChrome(_ context: OpaquePointer, width: Int, height: Int,
                                    titleHeight: Int, title: String,
                                    style: ControlStyle = .standard) {
        CairoDrawing.setSource(context, style.windowBackground)
        cairo_paint(context)
        CairoDrawing.setSource(context, style.windowLight)
        cairo_rectangle(context, 1, 1, Double(width - 2), Double(height - 2))
        cairo_set_line_width(context, 2)
        cairo_stroke(context)
        cairo_rectangle(context, 2, 2, Double(width - 4), Double(titleHeight))
        CairoDrawing.verticalGradient(context, top: 0, bottom: Double(titleHeight),
                                      stops: style.titleStops)
        CairoDrawing.font(context, style.fontFamily, size: 12, bold: true)
        CairoDrawing.setSource(context, style.titleText)
        CairoDrawing.showText(context, title, x: 10, y: Double(titleHeight / 2 + 6))
    }

    /// Raised popup background (menus).
    public static func popupBackground(_ context: OpaquePointer, width: Int, height: Int,
                                       style: ControlStyle = .standard) {
        CairoDrawing.fill(context, PixelRect(x: 0, y: 0, width: width, height: height), style.windowBackground)
        cairo_set_line_width(context, 2)
        CairoDrawing.setSource(context, style.windowLight)
        cairo_move_to(context, 1, Double(height - 1))
        cairo_line_to(context, 1, 1)
        cairo_line_to(context, Double(width - 1), 1)
        cairo_stroke(context)
        CairoDrawing.setSource(context, style.windowShadow)
        cairo_move_to(context, Double(width - 1), 1)
        cairo_line_to(context, Double(width - 1), Double(height - 1))
        cairo_line_to(context, 1, Double(height - 1))
        cairo_stroke(context)
    }

    // MARK: Buttons

    public static func pushButton(_ context: OpaquePointer, _ rect: PixelRect, label: String,
                                  pressed: Bool = false, enabled: Bool = true, style: ControlStyle = .standard) {
        cairo_rectangle(context, Double(rect.x), Double(rect.y), Double(rect.width), Double(rect.height))
        CairoDrawing.verticalGradient(
            context, top: Double(rect.y), bottom: Double(rect.maxY),
            from: pressed ? style.buttonPressedTop : style.buttonTop,
            to: pressed ? style.buttonPressedBottom : style.buttonBottom, preserve: true
        )
        CairoDrawing.setSource(context, style.buttonBorder)
        cairo_set_line_width(context, 1)
        cairo_stroke(context)
        CairoDrawing.font(context, style.fontFamily, size: 11, bold: true)
        let extents = CairoDrawing.extents(context, label)
        CairoDrawing.setSource(context, enabled ? style.text : style.disabledText)
        CairoDrawing.showText(context, label, x: Double(rect.x) + (Double(rect.width) - extents.width) / 2,
                              y: Double(rect.y + 16))
    }

    // MARK: Toggles

    public static func checkBox(_ context: OpaquePointer, x: Double, y: Double, checked: Bool,
                                style: ControlStyle = .standard) {
        CairoDrawing.setSource(context, style.checkFill)
        cairo_rectangle(context, x, y, 14, 14)
        cairo_fill_preserve(context)
        CairoDrawing.setSource(context, style.checkBorder)
        cairo_set_line_width(context, 1)
        cairo_stroke(context)
        guard checked else { return }
        CairoDrawing.setSource(context, style.checkMark)
        cairo_set_line_width(context, 2)
        cairo_move_to(context, x + 3, y + 7)
        cairo_line_to(context, x + 6, y + 10)
        cairo_line_to(context, x + 12, y + 3)
        cairo_stroke(context)
    }

    // MARK: Text

    public static func label(_ context: OpaquePointer, _ text: String, x: Double, y: Double,
                             size: Double = 11, bold: Bool = false, color: RGBColor? = nil,
                             style: ControlStyle = .standard) {
        CairoDrawing.font(context, style.fontFamily, size: size, bold: bold)
        CairoDrawing.setSource(context, color ?? style.text)
        CairoDrawing.showText(context, text, x: x, y: y)
    }

    /// Single-line entry with a caret after the text.
    public static func textField(_ context: OpaquePointer, _ rect: PixelRect, text: String,
                                 showsCaret: Bool = true, style: ControlStyle = .standard) {
        CairoDrawing.setSource(context, style.fieldFill)
        cairo_rectangle(context, Double(rect.x), Double(rect.y), Double(rect.width), Double(rect.height))
        cairo_fill_preserve(context)
        CairoDrawing.setSource(context, style.fieldBorder)
        cairo_set_line_width(context, 1)
        cairo_stroke(context)
        cairo_save(context)
        cairo_rectangle(context, Double(rect.x + 6), Double(rect.y + 1), Double(rect.width - 12), Double(rect.height - 2))
        cairo_clip(context)
        defer { cairo_restore(context) }
        CairoDrawing.setSource(context, style.fieldText)
        CairoDrawing.showText(context, text, x: Double(rect.x + 7), y: Double(rect.y + 20))
        guard showsCaret else { return }
        let extents = CairoDrawing.extents(context, text)
        let caretX = min(Double(rect.x + 7) + extents.x_advance, Double(rect.maxX - 7))
        CairoDrawing.setSource(context, style.caret)
        cairo_set_line_width(context, 1)
        cairo_move_to(context, caretX, Double(rect.y + 4))
        cairo_line_to(context, caretX, Double(rect.y + 26))
        cairo_stroke(context)
    }

    // MARK: Lists and menus

    public static func horizontalRule(_ context: OpaquePointer, x: Double, y: Double, width: Double,
                                      color: RGBColor) {
        CairoDrawing.setSource(context, color)
        cairo_set_line_width(context, 1)
        cairo_move_to(context, x, y)
        cairo_line_to(context, x + width, y)
        cairo_stroke(context)
    }

    public struct MenuRow {
        public var label: String
        public var mnemonic: String?
        public var shortcut: String?
        public var isSeparator: Bool

        public init(label: String, mnemonic: String? = nil, shortcut: String? = nil, isSeparator: Bool = false) {
            self.label = label
            self.mnemonic = mnemonic
            self.shortcut = shortcut
            self.isSeparator = isSeparator
        }
    }

    /// One menu row inside `rect` (full menu width, one item high). The
    /// caller repaints the row background first when used for damage
    /// repair; `menuRow` paints it itself.
    public static func menuRow(_ context: OpaquePointer, _ row: MenuRow, rect: PixelRect,
                               highlighted: Bool, style: ControlStyle = .standard) {
        let y = Double(rect.y)
        let height = Double(rect.height)
        let width = Double(rect.width)
        CairoDrawing.fill(context, PixelRect(x: rect.x + 3, y: rect.y, width: rect.width - 6, height: rect.height),
                          style.windowBackground)
        if row.isSeparator {
            horizontalRule(context, x: 8, y: y + height / 2, width: width - 16, color: style.menuSeparator)
            return
        }
        if highlighted {
            CairoDrawing.fill(context, PixelRect(x: rect.x + 3, y: rect.y + 1, width: rect.width - 6,
                                                 height: rect.height - 2), style.menuSelection)
        }
        CairoDrawing.font(context, style.fontFamily, size: 12)
        CairoDrawing.setSource(context, highlighted ? style.menuSelectedText : style.menuText)
        CairoDrawing.showText(context, row.label, x: 12, y: y + 18)
        if let mnemonic = row.mnemonic,
           let range = row.label.range(of: mnemonic, options: .caseInsensitive) {
            let prefix = CairoDrawing.extents(context, String(row.label[..<range.lowerBound]))
            let marked = CairoDrawing.extents(context, String(row.label[range]))
            let underlineX = 12 + prefix.x_advance
            cairo_move_to(context, underlineX, y + 19)
            cairo_line_to(context, underlineX + marked.x_advance, y + 19)
            cairo_set_line_width(context, 1)
            cairo_stroke(context)
        }
        if let shortcut = row.shortcut {
            CairoDrawing.fontSize(context, 10)
            let extents = CairoDrawing.extents(context, shortcut)
            CairoDrawing.showText(context, shortcut, x: width - 12 - extents.width, y: y + 17)
            CairoDrawing.fontSize(context, 12)
        }
    }
}
