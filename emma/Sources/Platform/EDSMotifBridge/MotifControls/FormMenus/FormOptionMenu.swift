import CCairo
import EDSGeometry
import CX11
import MotifGraphics

/// A button that shows the chosen one of several values and opens them as
/// a menu (XmOptionMenu).
public final class FormOptionMenu: FormControl {
    public private(set) var labels: [String]
    public var selected: Int { didSet { if selected != oldValue { redraw() } } }
    public var onChange: (Int) -> Void = { _ in }

    public init(_ frame: PixelRect, _ labels: [String], selected: Int = 0) {
        self.labels = labels
        self.selected = selected
        super.init(frame)
    }

    public func replace(_ labels: [String], selected: Int) {
        self.labels = labels
        self.selected = selected
        redraw()
    }

    public override var acceptsFocus: Bool { true }

    public override func draw(_ context: OpaquePointer, focused: Bool) {
        let style = ControlStyle.standard
        Controls.pushButton(context, frame, label: "", enabled: isEnabled)
        let color = isEnabled ? style.text : style.disabledText
        Controls.label(context, TextLayout.fit(labels.indices.contains(selected) ? labels[selected] : "", width: frame.width - 34, size: 12),
                       x: Double(frame.x + 10), y: Double(frame.y + frame.height / 2) + 4.5, size: 12, color: color)
        let x = Double(frame.maxX - 17), y = Double(frame.y + frame.height / 2)
        CairoDrawing.setSource(context, color)
        for sign in [-1.0, 1.0] {
            cairo_move_to(context, x - 4, y + sign * 2)
            cairo_line_to(context, x + 4, y + sign * 2)
            cairo_line_to(context, x, y + sign * 6)
            cairo_close_path(context)
            cairo_fill(context)
        }
        if focused { Controls.focusRing(context, frame.insetBy(3, 3)) }
    }

    public override func pointerDown(x: Int, y: Int, time: Time) { open(time: time) }

    public override func key(_ key: FormKey) -> Bool {
        switch key.symbol {
        case .up: choose(selected - 1)
        case .down: choose(selected + 1)
        case .space: _ = activate()
        default: return false
        }
        return true
    }

    public override func activate() -> Bool {
        open(time: 0)
        form?.context.menus.selectFirst()
        return true
    }

    public override func wheel(_ lines: Int) { choose(selected + lines.signum()) }

    private func open(time: Time) {
        guard let form else { return }
        let corner = form.position
        form.context.menus.open(labels.enumerated().map { index, label in
            FormMenuItem(label, isChecked: index == selected) { [weak self] in self?.choose(index) }
        }, x: corner.x + frame.x, y: corner.y + frame.maxY, time: time)
    }

    private func choose(_ index: Int) {
        guard labels.indices.contains(index), index != selected else { return }
        selected = index
        onChange(index)
    }
}
