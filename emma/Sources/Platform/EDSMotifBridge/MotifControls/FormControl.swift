import CCairo
import EDSGeometry
import CX11
import MotifGraphics
import MotifTheme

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
            form?.controlMoved(from: oldValue, to: frame)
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
    /// The control has another place; the form repaints both after it.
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
