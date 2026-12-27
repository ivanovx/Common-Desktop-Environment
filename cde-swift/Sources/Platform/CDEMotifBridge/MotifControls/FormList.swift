import CCairo
import CDEGeometry
import CX11
import MotifGraphics

/// List with a scroll bar (XmScrolledList).
public final class FormList: FormControl {
    public private(set) var model: ListModel
    /// The user changed the selection. The row is the one that was clicked.
    public var onChange: (Int) -> Void = { _ in }
    /// Double click.
    public var onActivate: (Int) -> Void = { _ in }
    var grip: Int?
    var lastClick: (row: Int, time: Time)?

    /// The height is rounded down to whole rows.
    public init(_ frame: PixelRect, _ items: [String], policy: ListModel.Policy = .single) {
        let rows = Self.rows(in: frame)
        model = ListModel(items: items, visibleRows: rows, policy: policy)
        super.init(PixelRect(x: frame.x, y: frame.y, width: frame.width, height: rows * Controls.ListMetrics.rowHeight + 4))
    }

    private static func rows(in frame: PixelRect) -> Int { max(1, (frame.height - 4) / Controls.ListMetrics.rowHeight) }
    public override func frameChanged() { model.resize(visibleRows: Self.rows(in: frame)) }
    /// The right button selected this row first.
    public var onMenu: ((Int, Time) -> Void)?
    public override func menuRequest(x: Int, y: Int, time: Time) -> Bool {
        guard let onMenu else { return false }
        let row = model.top + (y - frame.y - 2) / Controls.ListMetrics.rowHeight
        guard model.items.indices.contains(row) else { return false }
        if !model.selected.contains(row) { change(row) { $0.activate(row) } }
        onMenu(row, time)
        return true
    }

    public var selected: Set<Int> {
        get { model.selected }
        set { model.select(newValue); redraw() }
    }

    public func replace(_ items: [String], selected: Set<Int>) {
        model.replace(items, selected: selected)
        redraw()
    }

    public override var acceptsFocus: Bool { true }
    private var bar: PixelRect { Controls.listBar(frame) }

    public override func draw(_ context: OpaquePointer, focused: Bool) {
        Controls.list(context, frame, model, enabled: isEnabled, focused: focused)
    }

    public override func pointerDown(x: Int, y: Int, time: Time) {
        if let thumb = model.thumb(in: bar), bar.contains(x: x, y: y) {
            if thumb.contains(x: x, y: y) { grip = y - thumb.y } else { scroll(y < thumb.y ? -model.visibleRows : model.visibleRows) }
            return
        }
        let row = model.top + (y - frame.y - 2) / Controls.ListMetrics.rowHeight
        guard model.items.indices.contains(row), row < model.top + model.visibleRows else { return }
        let isDouble = lastClick.map { $0.row == row && time >= $0.time && time - $0.time < 400 } ?? false
        lastClick = isDouble ? nil : (row, time)
        if isDouble, model.policy == .single { return onActivate(row) }
        change(row) { $0.activate(row) }
    }

    public override func pointerMoved(x: Int, y: Int) {
        guard let grip else { return }
        model.scroll(to: model.top(forThumbAt: y - grip, in: bar))
        redraw()
    }

    public override func pointerUp(x: Int, y: Int) { grip = nil }
    public override func wheel(_ lines: Int) { scroll(lines) }

    public override func key(_ key: FormKey) -> Bool {
        switch key.symbol {
        case .up: move(-1)
        case .down: move(1)
        case .pageUp: move(-model.visibleRows)
        case .pageDown: move(model.visibleRows)
        case .home: move(-model.items.count)
        case .end: move(model.items.count)
        case .space: change(model.cursor) { $0.activate($0.cursor) }
        default: return false
        }
        return true
    }

    func move(_ distance: Int) { change(nil) { $0.move(by: distance) } }

    private func change(_ row: Int?, _ body: (inout ListModel) -> Bool) {
        let isChanged = body(&model)
        redraw()
        if isChanged { onChange(row ?? model.cursor) }
    }

    private func scroll(_ lines: Int) {
        model.scroll(to: model.top + lines)
        redraw()
    }
}
