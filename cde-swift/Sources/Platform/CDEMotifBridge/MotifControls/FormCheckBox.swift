import CDEGeometry
import CX11
import MotifGraphics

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
