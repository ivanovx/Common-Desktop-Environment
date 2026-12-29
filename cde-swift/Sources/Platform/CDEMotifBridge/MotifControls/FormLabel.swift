import CDEGeometry
import CX11
import MotifGraphics
import MotifX11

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
        // Larger text grows half up and half down, inside its line.
        let baseline = size + size * (TextScale.factor - 1) / 2
        for (index, line) in lines.enumerated() {
            Controls.label(context, line.text, x: Double(frame.x) + line.x, y: Double(frame.y + index * lineHeight) + baseline,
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
