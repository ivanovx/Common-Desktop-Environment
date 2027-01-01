import EDSGeometry
import CX11
import MotifGraphics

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
