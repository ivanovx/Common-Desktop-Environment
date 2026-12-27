import CCairo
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
    struct Line { let text: String, x: Double }
    /// The broken text: measured once per text and size, not on every repaint.
    var lines: [Line]?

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
