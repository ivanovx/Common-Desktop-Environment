import CCairo
import EDSGeometry
import CX11
import MotifGraphics

/// Several lines of text with a scroll bar (XmScrolledText), in a font of
/// fixed width.
public final class FormTextArea: FormControl {
    private var model: TextModel
    private var lines: TextLines
    public let isEditable: Bool
    private let wraps: Bool
    private var top = 0, left = 0
    private var isSelecting = false, grip: Int?
    /// The column that Up and Down keep to.
    private var column: Int?
    public var onChange: () -> Void = {}
    /// Lines in another style, like headings: the text of the line decides.
    public var isBold: (String) -> Bool = { _ in false }

    private static let font = "Monospace", size = 12.0, lineHeight = 17, margin = 6
    private static let advance: Double = TextLayout.width(String(repeating: "0", count: 100), size: size, family: font) / 100

    public init(_ frame: PixelRect, _ text: String = "", editable: Bool = true, wraps: Bool = true) {
        model = TextModel(text)
        isEditable = editable
        self.wraps = wraps
        lines = TextLines([])
        super.init(frame)
        model.move(to: 0)
        layout()
    }

    public var text: String {
        get { model.text }
        set {
            model.replaceAll(newValue)
            model.move(to: 0)
            (top, left) = (0, 0)
            layout()
            redraw()
        }
    }

    public override func frameChanged() { layout() }
    public override var acceptsFocus: Bool { true }

    private var bar: PixelRect { Controls.listBar(frame) }
    private var content: PixelRect {
        PixelRect(x: frame.x + Self.margin, y: frame.y + 4, width: frame.width - 2 * Self.margin - Controls.ListMetrics.barWidth, height: frame.height - 8)
    }
    private var visibleRows: Int { max(1, content.height / Self.lineHeight) }
    private var visibleColumns: Int { max(1, Int(Double(content.width) / Self.advance)) }
    private var maximumTop: Int { max(0, lines.lines.count - visibleRows) }

    private func layout() {
        lines = TextLines(model.characters, columns: wraps ? visibleColumns : nil)
        top = min(top, maximumTop)
    }

    /// Adds at the end and shows it, for messages that come one by one.
    public func append(_ text: String) {
        let caret = model.caret
        model.move(to: model.characters.count)
        model.insert(text)
        model.move(to: caret)
        layout()
        top = maximumTop
        redraw()
    }

    public override func draw(_ context: OpaquePointer, focused: Bool) {
        let style = ControlStyle.standard, selection = model.selection
        Controls.textField(context, frame, text: "", showsCaret: false)
        cairo_save(context)
        cairo_rectangle(context, Double(content.x - 2), Double(content.y), Double(content.width + 4), Double(content.height))
        cairo_clip(context)
        let caret = lines.place(of: model.caret)
        for row in top..<min(lines.lines.count, top + visibleRows) {
            let range = lines.lines[row], y = content.y + (row - top) * Self.lineHeight
            let marked = range.clamped(to: selection)
            if !selection.isEmpty, !marked.isEmpty || (range.isEmpty && selection.contains(range.lowerBound)) {
                let start = Double(marked.lowerBound - range.lowerBound - left) * Self.advance
                CairoDrawing.fill(context, PixelRect(x: content.x + Int(start), y: y, width: max(4, Int(Double(marked.count) * Self.advance)),
                                                     height: Self.lineHeight), style.rowHighlight)
            }
            let line = String(model.characters[range].dropFirst(left))
            CairoDrawing.font(context, Self.font, size: Self.size, bold: isBold(line))
            CairoDrawing.setSource(context, isEnabled ? style.fieldText : style.disabledText)
            CairoDrawing.showText(context, line.replacingTabs(), x: Double(content.x), y: Double(y + 13))
            if focused, isEditable, row == caret.line {
                let x = Double(content.x) + (Double(caret.column - left) * Self.advance).rounded() + 0.5
                CairoDrawing.setSource(context, style.caret)
                cairo_set_line_width(context, 1)
                cairo_move_to(context, x, Double(y + 1))
                cairo_line_to(context, x, Double(y + Self.lineHeight - 1))
                cairo_stroke(context)
            }
        }
        cairo_restore(context)
        Controls.scrollBar(context, bar, thumb: thumb, enabled: isEnabled)
        if focused, !isEditable { Controls.focusRing(context, frame.insetBy(2, 2)) }
    }

    /// Reuses the arithmetic of the list.
    private var scroller: ListModel {
        var model = ListModel(items: Array(repeating: "", count: lines.lines.count), visibleRows: visibleRows)
        model.scroll(to: top)
        return model
    }
    private var thumb: PixelRect? { scroller.thumb(in: bar) }

    private func position(x: Int, y: Int) -> Int {
        let column = Int((Double(x - content.x) / Self.advance).rounded()) + left
        return lines.position(line: top + Int((Double(y - content.y) / Double(Self.lineHeight)).rounded(.down)), column: column)
    }

    public override func pointerDown(x: Int, y: Int, time: Time) {
        if bar.contains(x: x, y: y) {
            guard let thumb else { return }
            if thumb.contains(x: x, y: y) { grip = y - thumb.y } else { scroll(y < thumb.y ? -visibleRows : visibleRows) }
            return
        }
        isSelecting = true
        column = nil
        model.move(to: position(x: x, y: y))
        redraw()
    }

    public override func pointerMoved(x: Int, y: Int) {
        if let grip {
            top = scroller.top(forThumbAt: y - grip, in: bar)
        } else if isSelecting {
            model.move(to: position(x: x, y: y), extending: true)
            reveal()
        }
        redraw()
    }

    public override func pointerUp(x: Int, y: Int) {
        (isSelecting, grip) = (false, nil)
        form?.context.clipboard.copy(model.selectedText, to: .primary)
    }

    public override func wheel(_ lines: Int) { scroll(lines) }

    private func scroll(_ count: Int) {
        top = min(max(0, top + count), maximumTop)
        redraw()
    }

    public override func pasteRequest(x: Int, y: Int, time: Time) {
        guard isEditable else { return }
        model.move(to: position(x: x, y: y))
        form?.context.clipboard.paste(.primary, time: time) { [weak self] in self?.insert($0) }
    }

    private func insert(_ text: String) {
        model.insert(text)
        changed()
    }

    private func changed() {
        layout()
        reveal()
        redraw()
        onChange()
    }

    private func reveal() {
        let place = lines.place(of: model.caret)
        if place.line < top { top = place.line } else if place.line >= top + visibleRows { top = place.line - visibleRows + 1 }
        if place.column < left { left = max(0, place.column - 8) } else if place.column > left + visibleColumns - 1 {
            left = place.column - visibleColumns + (wraps ? 0 : 8)
        }
        if wraps { left = 0 }
    }

    public override func key(_ key: FormKey) -> Bool {
        let old = model.characters, place = lines.place(of: model.caret)
        var kept: Int?
        func vertical(_ distance: Int) {
            let wanted = column ?? place.column
            kept = wanted
            let line = place.line + distance
            model.move(to: lines.position(line: min(max(line, 0), lines.lines.count - 1), column: wanted), extending: key.isShift)
        }
        switch key.symbol {
        case .up where !isEditable: scroll(-1); return true
        case .down where !isEditable: scroll(1); return true
        case .left: model.moveLeft(extending: key.isShift)
        case .right: model.moveRight(extending: key.isShift)
        case .up: vertical(-1)
        case .down: vertical(1)
        case .pageUp: if isEditable { vertical(-visibleRows) } else { scroll(-visibleRows); return true }
        case .pageDown: if isEditable { vertical(visibleRows) } else { scroll(visibleRows); return true }
        case .home: model.move(to: lines.lines[place.line].lowerBound, extending: key.isShift)
        case .end: model.move(to: lines.lines[place.line].upperBound, extending: key.isShift)
        case .backspace where isEditable: model.deleteBackward()
        case .delete where isEditable: model.deleteForward()
        default:
            if let command = key.command,
               TextCommands.run(command, on: &model, form: form, isEditable: isEditable, paste: { [weak self] in self?.insert($0) }) { break }
            guard isEditable, let typed = key.text else { return false }
            model.insert(typed)
        }
        column = kept
        if model.characters != old { changed() } else {
            reveal()
            redraw()
        }
        return true
    }

    public override func activate() -> Bool {
        guard isEditable else { return false }
        insert("\n")
        return true
    }
}

private extension String {
    /// Cairo shows nothing useful for a tab.
    func replacingTabs() -> String { String(map { $0 == "\t" ? " " : $0 }) }
}
