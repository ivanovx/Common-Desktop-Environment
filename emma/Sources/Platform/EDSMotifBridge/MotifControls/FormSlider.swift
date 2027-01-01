import CCairo
import EDSGeometry
import CX11
import MotifGraphics
import MotifTheme

/// Slider with a title to the left and its value to the right.
public final class FormSlider: FormControl {
    private static let thumbLength = 22
    var model: SliderModel
    let title: String, titleWidth: Int, valueWidth: Int
    private let format: (Int) -> String
    /// Distance from the thumb's edge to the pointer while it is dragged.
    var grip: Int?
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
    var thumb: PixelRect { model.thumb(in: track, length: Self.thumbLength) }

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

    func move(to value: Int) {
        guard model.set(value) else { return }
        hasMoved = true
        redraw()
        onDrag(model.value)
    }
}
