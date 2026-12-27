import CCairo
import CX11
import MotifGraphics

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
    let label: String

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
    static let rowHeight = 22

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
