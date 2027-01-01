import CCairo
import CX11
import MotifGraphics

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
