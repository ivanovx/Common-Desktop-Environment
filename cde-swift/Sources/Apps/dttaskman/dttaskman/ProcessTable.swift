import CCairo
import CDEGeometry
import CX11
import DtTaskCore
import MotifControls
import MotifGraphics

/// The processes in columns. A click on a title sorts by it, a second one
/// turns the order around.
final class ProcessTable: FormControl {
    private(set) var entries: [ProcessEntry] = []
    private var model = ListModel(items: [], visibleRows: 1)
    private var column = ProcessColumn.cpu, isDescending = true
    /// Where the pointer holds the thumb of the scroll bar.
    private var grip: Int?
    var onSelect: () -> Void = {}
    /// The right button on a process that it selected first; screen position.
    var onMenu: (Int, Int, Time) -> Void = { _, _, _ in }
    var onDelete: () -> Void = {}

    private static let headerHeight = 22, rowHeight = Controls.ListMetrics.rowHeight, barWidth = Controls.ListMetrics.barWidth

    var selection: ProcessEntry? { model.selected.first.map { entries[$0] } }

    /// Other values of the same list: the selected process stays selected
    /// wherever it goes, and the view does not move.
    func update(_ new: [ProcessEntry]) { show(new, selected: selection?.identity, top: model.top) }

    /// Another list.
    func replace(_ new: [ProcessEntry]) {
        show(new, selected: nil, top: 0)
        onSelect()
    }

    private func show(_ new: [ProcessEntry], selected: ProcessIdentity?, top: Int) {
        let hadSelection = selection != nil
        entries = column.sort(new, descending: isDescending)
        let row = selected.flatMap { identity in entries.firstIndex { $0.identity == identity } }
        model.replace(entries.map(\.name), selected: row.map { [$0] } ?? [])
        model.scroll(to: top)
        redraw()
        if hadSelection, row == nil { onSelect() }
    }

    // MARK: places

    override func frameChanged() { model.resize(visibleRows: max(1, (frame.height - Self.headerHeight - 2) / Self.rowHeight)) }
    override var acceptsFocus: Bool { true }

    private var rows: PixelRect {
        PixelRect(x: frame.x + 1, y: frame.y + Self.headerHeight, width: frame.width - 2 - Self.barWidth,
                  height: model.visibleRows * Self.rowHeight)
    }
    private var bar: PixelRect {
        PixelRect(x: frame.maxX - 1 - Self.barWidth, y: rows.y, width: Self.barWidth, height: frame.maxY - 1 - rows.y)
    }

    /// The command gets what the others leave.
    private var columns: [(column: ProcessColumn, rect: PixelRect)] {
        let widths: [ProcessColumn: Int] = [.name: 160, .pid: 66, .cpu: 66, .memory: 78, .swap: 78, .state: 72]
        var x = rows.x
        return ProcessColumn.allCases.map { column in
            let width = widths[column] ?? max(60, rows.maxX - x)
            defer { x += width }
            return (column, PixelRect(x: x, y: frame.y + 1, width: width, height: Self.headerHeight - 1))
        }
    }

    // MARK: drawing

    override func draw(_ context: OpaquePointer, focused: Bool) {
        let style = ControlStyle.standard
        CairoDrawing.fill(context, frame, style.fieldBorder)
        CairoDrawing.fill(context, frame.insetBy(1, 1), style.fieldFill)
        let columns = columns
        for (column, rect) in columns { drawTitle(context, column, rect) }
        for index in model.top..<min(entries.count, model.top + model.visibleRows) {
            let line = PixelRect(x: rows.x, y: rows.y + (index - model.top) * Self.rowHeight, width: rows.width, height: Self.rowHeight)
            let isSelected = model.selected.contains(index), entry = entries[index]
            if isSelected { CairoDrawing.fill(context, line, style.menuSelection) }
            let color = isSelected ? style.menuSelectedText : entry.canEnd ? style.listText : style.disabledText
            for (column, rect) in columns {
                drawCell(context, column.text(entry), column, PixelRect(x: rect.x, y: line.y, width: rect.width, height: line.height)) {
                    Controls.label(context, $0, x: $1, y: Double(line.y + 13), size: 12, color: color)
                }
            }
            if focused, index == model.cursor {
                var ring = style
                if isSelected { ring.focus = style.menuSelectedText }
                Controls.focusRing(context, line.insetBy(1, 1), style: ring)
            }
        }
        Controls.scrollBar(context, bar, thumb: model.thumb(in: bar))
    }

    private func drawTitle(_ context: OpaquePointer, _ column: ProcessColumn, _ rect: PixelRect) {
        let style = ControlStyle.standard
        cairo_rectangle(context, Double(rect.x), Double(rect.y), Double(rect.width), Double(rect.height))
        CairoDrawing.verticalGradient(context, top: Double(rect.y), bottom: Double(rect.maxY), from: style.buttonTop, to: style.buttonBottom)
        CairoDrawing.fill(context, PixelRect(x: rect.maxX - 1, y: rect.y, width: 1, height: rect.height), style.divider)
        let title = column.title + (column == self.column ? (isDescending ? " ▾" : " ▴") : "")
        drawCell(context, title, column, rect, bold: column == self.column) {
            Controls.label(context, $0, x: $1, y: Double(rect.y + 14), size: 12, bold: column == self.column)
        }
    }

    /// Clips the text to its cell; numbers go to the right side.
    private func drawCell(_ context: OpaquePointer, _ text: String, _ column: ProcessColumn, _ cell: PixelRect,
                          bold: Bool = false, _ label: (String, Double) -> Void) {
        let room = cell.insetBy(6, 0)
        cairo_save(context)
        cairo_rectangle(context, Double(room.x), Double(room.y), Double(room.width), Double(room.height))
        cairo_clip(context)
        // Long command lines: what cannot be seen is not measured or drawn.
        let text = String(text.prefix(300))
        label(text, column.isNumber ? Double(room.maxX) - TextLayout.width(text, size: 12, bold: bold) : Double(room.x))
        cairo_restore(context)
    }

    // MARK: input

    private func row(at y: Int) -> Int? {
        guard y >= rows.y, y < rows.maxY else { return nil }
        let row = model.top + (y - rows.y) / Self.rowHeight
        return entries.indices.contains(row) ? row : nil
    }

    override func pointerDown(x: Int, y: Int, time: Time) {
        if let thumb = model.thumb(in: bar), bar.contains(x: x, y: y) {
            if thumb.contains(x: x, y: y) { grip = y - thumb.y } else { wheel(y < thumb.y ? -model.visibleRows : model.visibleRows) }
        } else if let title = columns.first(where: { $0.rect.contains(x: x, y: y) }) {
            sort(by: title.column)
        } else if let row = row(at: y) {
            select { $0.activate(row) }
        }
    }

    override func pointerMoved(x: Int, y: Int) {
        guard let grip else { return }
        model.scroll(to: model.top(forThumbAt: y - grip, in: bar))
        redraw()
    }

    override func pointerUp(x: Int, y: Int) { grip = nil }

    override func wheel(_ lines: Int) {
        model.scroll(to: model.top + lines)
        redraw()
    }

    override func menuRequest(x: Int, y: Int, time: Time) -> Bool {
        guard let row = row(at: y), let corner = form?.position else { return false }
        select { $0.activate(row) }
        onMenu(corner.x + x, corner.y + y, time)
        return true
    }

    override func key(_ key: FormKey) -> Bool {
        switch key.symbol {
        case .up: select { $0.move(by: -1) }
        case .down: select { $0.move(by: 1) }
        case .pageUp: select { $0.move(by: -$0.visibleRows) }
        case .pageDown: select { $0.move(by: $0.visibleRows) }
        case .home: select { $0.move(by: -$0.items.count) }
        case .end: select { $0.move(by: $0.items.count) }
        case .delete: onDelete()
        default: return false
        }
        return true
    }

    private func select(_ body: (inout ListModel) -> Bool) {
        let isChanged = body(&model)
        redraw()
        if isChanged { onSelect() }
    }

    private func sort(by new: ProcessColumn) {
        isDescending = new == column ? !isDescending : new.startsDescending
        column = new
        show(entries, selected: selection?.identity, top: 0)
    }
}
