import CCairo
import CX11
import MotifGraphics
import MotifTheme

/// A key press as the controls of a form see it.
public struct FormKey: Sendable {
    public enum Symbol: Sendable, Equatable {
        case left, right, up, down, pageUp, pageDown, home, end, space, backspace, delete, other
    }
    public var symbol: Symbol
    /// What the key types, if anything.
    public var text: String?
    public var isShift = false
    /// The letter of Ctrl with a letter, in lower case.
    public var command: Character?

    public init(_ symbol: Symbol, text: String? = nil) {
        self.symbol = symbol
        self.text = text
    }

    init(keysym: KeySym, isControl: Bool, isAlt: Bool, isShift: Bool) {
        // XK_Left, XK_KP_Left, ...
        symbol = switch keysym {
        case 0xff51, 0xff96: .left
        case 0xff52, 0xff97: .up
        case 0xff53, 0xff98: .right
        case 0xff54, 0xff99: .down
        case 0xff55, 0xff9a: .pageUp
        case 0xff56, 0xff9b: .pageDown
        case 0xff50, 0xff95: .home
        case 0xff57, 0xff9c: .end
        case 0x20: .space
        case 0xff08: .backspace
        case 0xffff, 0xff9f: .delete
        default: .other
        }
        self.isShift = isShift
        let typed = KeySymbolText.text(for: keysym)
        text = isControl || isAlt ? nil : typed
        command = isControl ? typed?.lowercased().first : nil
    }
}

/// One control of a FormWindow. It knows its rectangle, draws itself there
/// and repaints nothing else.
open class FormControl {
    public internal(set) weak var form: FormWindow?
    /// Where the form keeps this control's geometry and state.
    public internal(set) var id = WidgetID.none
    /// A program moves its controls when the window gets another size.
    public var frame: PixelRect {
        didSet {
            guard frame != oldValue else { return }
            form?.syncNode(self)
            frameChanged()
        }
    }
    public var isEnabled = true {
        didSet {
            guard isEnabled != oldValue else { return }
            form?.syncNode(self)
            form?.controlChanged(self)
        }
    }
    public var isHidden = false {
        didSet {
            guard isHidden != oldValue else { return }
            form?.syncNode(self)
            form?.controlChanged(self)
        }
    }

    public init(_ frame: PixelRect) { self.frame = frame }

    open var acceptsFocus: Bool { false }
    /// The control has another place; the form repaints after it.
    open func frameChanged() {}
    open func draw(_ context: OpaquePointer, focused: Bool) {}
    open func pointerDown(x: Int, y: Int, time: Time) {}
    open func pointerMoved(x: Int, y: Int) {}
    open func pointerUp(x: Int, y: Int) {}
    open func wheel(_ lines: Int) {}
    /// The middle button: paste the marked text there.
    open func pasteRequest(x: Int, y: Int, time: Time) {}
    /// The right button; true when the control has a menu of its own.
    open func menuRequest(x: Int, y: Int, time: Time) -> Bool { false }
    /// False lets the form use the key.
    open func key(_ key: FormKey) -> Bool { false }
    /// Return. False runs the default button of the form.
    open func activate() -> Bool { false }

    public func redraw() { form?.redraw(self) }
}

public final class FormLabel: FormControl {
    public var text: String { didSet { if text != oldValue { lines = nil; redraw() } } }
    public var isBold: Bool { didSet { lines = nil } }
    public var isCentered: Bool { didSet { lines = nil } }
    public let size: Double

    /// One line as it is drawn, `x` from the left edge of the frame.
    private struct Line { let text: String, x: Double }
    /// The broken text: measured once per text and size, not on every repaint.
    private var lines: [Line]?

    public init(_ frame: PixelRect, _ text: String, size: Double = 12, bold: Bool = false, centered: Bool = false) {
        self.text = text
        self.size = size
        isBold = bold
        isCentered = centered
        super.init(frame)
    }

    public override func draw(_ context: OpaquePointer, focused: Bool) {
        let lineHeight = Int(size * 1.4), lines = self.lines ?? layout(lineHeight: lineHeight)
        self.lines = lines
        for (index, line) in lines.enumerated() {
            Controls.label(context, line.text, x: Double(frame.x) + line.x, y: Double(frame.y + index * lineHeight) + size,
                           size: size, bold: isBold, color: isEnabled ? nil : ControlStyle.standard.disabledText)
        }
    }

    public override func frameChanged() { lines = nil }

    private func layout(lineHeight: Int) -> [Line] {
        TextLayout.wrap(text, width: frame.width, size: size, bold: isBold, lines: max(1, frame.height / lineHeight)).map {
            Line(text: $0, x: isCentered ? max(0, (Double(frame.width) - TextLayout.width($0, size: size, bold: isBold)) / 2).rounded() : 0)
        }
    }
}

/// Box with a title around other controls.
public final class FormGroup: FormControl {
    public var title: String { didSet { redraw() } }

    public init(_ frame: PixelRect, _ title: String) {
        self.title = title
        super.init(frame)
    }

    public override func draw(_ context: OpaquePointer, focused: Bool) { Controls.groupBox(context, frame, title: title) }
}

public final class FormButton: FormControl {
    public var label: String { didSet { redraw() } }
    public var action: () -> Void
    private var isPressed = false { didSet { if isPressed != oldValue { redraw() } } }
    private var isHeld = false

    public init(_ frame: PixelRect, _ label: String, action: @escaping () -> Void) {
        self.label = label
        self.action = action
        super.init(frame)
    }

    public override var acceptsFocus: Bool { true }

    public override func draw(_ context: OpaquePointer, focused: Bool) {
        Controls.pushButton(context, frame, label: label, pressed: isPressed, enabled: isEnabled)
        if focused { Controls.focusRing(context, frame.insetBy(3, 3)) }
    }

    public override func pointerDown(x: Int, y: Int, time: Time) { (isPressed, isHeld) = (true, true) }
    public override func pointerMoved(x: Int, y: Int) { if isHeld { isPressed = frame.contains(x: x, y: y) } }
    public override func pointerUp(x: Int, y: Int) {
        let isClick = isHeld && frame.contains(x: x, y: y)
        (isPressed, isHeld) = (false, false)
        if isClick { action() }
    }
    public override func key(_ key: FormKey) -> Bool {
        guard key.symbol == .space else { return false }
        action()
        return true
    }
    public override func activate() -> Bool { action(); return true }
}

public final class FormCheckBox: FormControl {
    public var isOn: Bool { didSet { if isOn != oldValue { redraw() } } }
    /// The user changed it; `isOn` has the new value.
    public var onChange: () -> Void = {}
    private let label: String

    public init(_ frame: PixelRect, _ label: String, isOn: Bool) {
        self.label = label
        self.isOn = isOn
        super.init(frame)
    }

    public override var acceptsFocus: Bool { true }

    public override func draw(_ context: OpaquePointer, focused: Bool) {
        Controls.toggle(context, frame, .check, label: label, isOn: isOn, enabled: isEnabled, focused: focused)
    }

    public override func pointerUp(x: Int, y: Int) { if frame.contains(x: x, y: y) { toggle() } }
    public override func key(_ key: FormKey) -> Bool {
        guard key.symbol == .space else { return false }
        toggle()
        return true
    }

    private func toggle() {
        isOn.toggle()
        onChange()
    }
}

/// Radio buttons, one of which is on (XmRadioBox). One stop for Tab; the
/// arrow keys go between the buttons.
public final class FormRadioGroup: FormControl {
    public var selected: Int { didSet { if selected != oldValue { redraw() } } }
    public var onChange: () -> Void = {}
    private let labels: [String]
    private let isVertical: Bool
    private static let rowHeight = 22

    public init(x: Int, y: Int, width: Int, _ labels: [String], selected: Int, vertical: Bool = true) {
        self.labels = labels
        self.selected = selected
        isVertical = vertical
        super.init(PixelRect(x: x, y: y, width: width, height: Self.rowHeight * (vertical ? labels.count : 1)))
    }

    public override var acceptsFocus: Bool { true }

    private func rect(_ index: Int) -> PixelRect {
        if isVertical {
            return PixelRect(x: frame.x, y: frame.y + index * Self.rowHeight, width: frame.width, height: Self.rowHeight)
        }
        let width = frame.width / max(1, labels.count)
        return PixelRect(x: frame.x + index * width, y: frame.y, width: width, height: Self.rowHeight)
    }

    public override func draw(_ context: OpaquePointer, focused: Bool) {
        for (index, label) in labels.enumerated() {
            Controls.toggle(context, rect(index), .radio, label: label, isOn: index == selected, enabled: isEnabled,
                            focused: focused && index == selected)
        }
    }

    public override func pointerUp(x: Int, y: Int) {
        if let index = labels.indices.first(where: { rect($0).contains(x: x, y: y) }) { choose(index) }
    }

    public override func key(_ key: FormKey) -> Bool {
        switch key.symbol {
        case .left, .up: choose((selected + labels.count - 1) % labels.count)
        case .right, .down: choose((selected + 1) % labels.count)
        default: return false
        }
        return true
    }

    private func choose(_ index: Int) {
        guard index != selected else { return }
        selected = index
        onChange()
    }
}

/// Slider with a title to the left and its value to the right.
public final class FormSlider: FormControl {
    private static let thumbLength = 22
    private var model: SliderModel
    private let title: String, titleWidth: Int, valueWidth: Int
    private let format: (Int) -> String
    /// Distance from the thumb's edge to the pointer while it is dragged.
    private var grip: Int?
    private var hasMoved = false

    /// Every step of a drag too.
    public var onDrag: (Int) -> Void = { _ in }
    /// The user let the slider go, or pressed a key.
    public var onChange: (Int) -> Void = { _ in }

    public init(_ frame: PixelRect, _ title: String, range: ClosedRange<Int>, value: Int, titleWidth: Int = 130,
                valueWidth: Int = 60, format: @escaping (Int) -> String = { String($0) }) {
        model = SliderModel(range: range, value: value)
        self.title = title
        self.titleWidth = titleWidth
        self.valueWidth = valueWidth
        self.format = format
        super.init(frame)
    }

    /// Setting it calls nobody.
    public var value: Int {
        get { model.value }
        set { if model.set(newValue) { redraw() } }
    }

    public override var acceptsFocus: Bool { true }

    private var track: PixelRect {
        PixelRect(x: frame.x + titleWidth, y: frame.y + (frame.height - 16) / 2,
                  width: frame.width - titleWidth - valueWidth - 8, height: 16)
    }
    private var thumb: PixelRect { model.thumb(in: track, length: Self.thumbLength) }

    public override func draw(_ context: OpaquePointer, focused: Bool) {
        let color = isEnabled ? nil : ControlStyle.standard.disabledText, y = Double(frame.y + frame.height / 2) + 4.5
        Controls.label(context, title, x: Double(frame.x), y: y, size: 12, color: color)
        Controls.slider(context, track: track, thumb: thumb, enabled: isEnabled, focused: focused)
        Controls.label(context, format(model.value), x: Double(track.maxX + 8), y: y, size: 12, color: color)
    }

    public override func pointerDown(x: Int, y: Int, time: Time) {
        hasMoved = false
        if thumb.contains(x: x, y: y) {
            grip = x - thumb.x
        } else if track.contains(x: x, y: y) {
            move(to: model.value + (x < thumb.x ? -model.page : model.page))
        }
    }

    public override func pointerMoved(x: Int, y: Int) {
        if let grip { move(to: model.value(forThumbAt: x - grip, in: track, length: Self.thumbLength)) }
    }

    public override func pointerUp(x: Int, y: Int) {
        grip = nil
        if hasMoved { onChange(model.value) }
        hasMoved = false
    }

    public override func wheel(_ lines: Int) {
        move(to: model.value - lines.signum())
        if hasMoved { onChange(model.value) }
        hasMoved = false
    }

    public override func key(_ key: FormKey) -> Bool {
        let target: Int
        switch key.symbol {
        case .left, .down: target = model.value - 1
        case .right, .up: target = model.value + 1
        case .pageDown: target = model.value - model.page
        case .pageUp: target = model.value + model.page
        case .home: target = model.range.lowerBound
        case .end: target = model.range.upperBound
        default: return false
        }
        move(to: target)
        if hasMoved { onChange(model.value) }
        hasMoved = false
        return true
    }

    private func move(to value: Int) {
        guard model.set(value) else { return }
        hasMoved = true
        redraw()
        onDrag(model.value)
    }
}

/// List with a scroll bar (XmScrolledList).
public final class FormList: FormControl {
    public private(set) var model: ListModel
    /// The user changed the selection. The row is the one that was clicked.
    public var onChange: (Int) -> Void = { _ in }
    /// Double click.
    public var onActivate: (Int) -> Void = { _ in }
    private var grip: Int?
    private var lastClick: (row: Int, time: Time)?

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

    private func move(_ distance: Int) { change(nil) { $0.move(by: distance) } }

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

/// A part of the form that the program draws and handles itself: pictures,
/// colour buttons, previews.
public final class FormCanvas: FormControl {
    public var onDraw: (OpaquePointer, Bool) -> Void = { _, _ in }
    /// Position in the canvas, and the server time of the click.
    public var onClick: ((Int, Int, Time) -> Void)?
    public var onKey: ((FormKey) -> Bool)?
    /// The pointer moves with the button down, and the button goes up.
    public var onDrag: (Int, Int) -> Void = { _, _ in }
    public var onRelease: (Int, Int) -> Void = { _, _ in }
    public var onMenu: ((Int, Int, Time) -> Void)?
    public var onWheel: (Int) -> Void = { _ in }

    public override var acceptsFocus: Bool { onKey != nil }
    public override func draw(_ context: OpaquePointer, focused: Bool) {
        cairo_save(context)
        cairo_rectangle(context, Double(frame.x), Double(frame.y), Double(frame.width), Double(frame.height))
        cairo_clip(context)
        onDraw(context, focused)
        cairo_restore(context)
    }
    public override func pointerDown(x: Int, y: Int, time: Time) { onClick?(x - frame.x, y - frame.y, time) }
    public override func pointerMoved(x: Int, y: Int) { onDrag(x - frame.x, y - frame.y) }
    public override func pointerUp(x: Int, y: Int) { onRelease(x - frame.x, y - frame.y) }
    public override func menuRequest(x: Int, y: Int, time: Time) -> Bool {
        onMenu?(x - frame.x, y - frame.y, time)
        return onMenu != nil
    }
    public override func wheel(_ lines: Int) { onWheel(lines) }
    public override func key(_ key: FormKey) -> Bool { onKey?(key) ?? false }
    /// Return does what Space does.
    public override func activate() -> Bool { onKey?(FormKey(.space)) ?? false }
}
