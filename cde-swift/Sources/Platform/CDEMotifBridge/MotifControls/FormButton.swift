import CCairo
import CDEGeometry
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
