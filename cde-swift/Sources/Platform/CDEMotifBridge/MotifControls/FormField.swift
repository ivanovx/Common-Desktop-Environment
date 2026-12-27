import CCairo
import CDEGeometry
import CX11
import MotifGraphics

/// One line of text (XmTextField). A secret one, for passwords, shows dots
/// and lets nobody copy its text.
public final class FormField: FormControl {
    private var model: TextModel
    /// The first visible character.
    private var first = 0
    private var isSelecting = false
    private var lastClick: Time = 0
    /// The user changed the text.
    public var onChange: () -> Void = {}
    /// Return; nil leaves it to the default button.
    public var onReturn: (() -> Void)?
    private let isSecret: Bool
    private static let margin = 7

    public init(_ frame: PixelRect, _ text: String = "", maximumLength: Int? = nil, isSecret: Bool = false) {
        self.isSecret = isSecret
        model = TextModel(text, maximumLength: maximumLength)
        super.init(frame)
    }

    /// Setting it puts the caret at the end and calls nobody.
    public var text: String {
        get { model.text }
        set {
            guard newValue != model.text else { return }
            model.replaceAll(newValue)
            first = 0
            redraw()
        }
    }

    public override var acceptsFocus: Bool { true }

    /// The text as it is drawn.
    private func shown(_ range: Range<Int>) -> String {
        isSecret ? String(repeating: "•", count: range.count) : String(model.characters[range])
    }

    private func width(_ range: Range<Int>) -> Double { TextLayout.width(shown(range), size: 12) }

    /// Keeps the caret visible.
    private func scroll() {
        let room = Double(frame.width - 2 * Self.margin)
        first = min(first, model.caret)
        while first < model.caret, width(first..<model.caret) > room { first += 1 }
        while first > 0, width(first - 1..<model.characters.count) < room { first -= 1 }
    }

    public override func draw(_ context: OpaquePointer, focused: Bool) {
        let style = ControlStyle.standard
        scroll()
        Controls.textField(context, frame, text: "", showsCaret: false)
        cairo_save(context)
        defer { cairo_restore(context) }
        cairo_rectangle(context, Double(frame.x + 4), Double(frame.y + 1), Double(frame.width - 8), Double(frame.height - 2))
        cairo_clip(context)
        let left = Double(frame.x + Self.margin), base = Double(frame.y + frame.height / 2) + 4.5, selection = model.selection
        let visible = first..<model.characters.count
        if focused, selection.upperBound > first, !selection.isEmpty {
            let start = width(first..<max(first, selection.lowerBound)), end = width(first..<selection.upperBound)
            CairoDrawing.fill(context, PixelRect(x: Int(left + start), y: frame.y + 4, width: Int((end - start).rounded(.up)), height: frame.height - 8),
                              style.rowHighlight)
        }
        Controls.label(context, shown(visible), x: left, y: base, size: 12, color: isEnabled ? style.fieldText : style.disabledText)
        guard focused else { return }
        let x = (left + width(first..<model.caret)).rounded() + 0.5
        CairoDrawing.setSource(context, style.caret)
        cairo_set_line_width(context, 1)
        cairo_move_to(context, x, Double(frame.y + 4))
        cairo_line_to(context, x, Double(frame.maxY - 4))
        cairo_stroke(context)
    }

    private func position(_ x: Int) -> Int {
        let target = Double(x - frame.x - Self.margin)
        guard target > 0 else { return first }
        var index = first
        while index < model.characters.count, width(first..<index + 1) < target + 3 { index += 1 }
        return index
    }

    public override func pointerDown(x: Int, y: Int, time: Time) {
        if time >= lastClick, time - lastClick < 400 {
            // The ends of words would tell something about a secret.
            if isSecret { model.selectAll() } else { model.selectWord(at: position(x)) }
        } else { model.move(to: position(x)) }
        lastClick = time
        isSelecting = true
        redraw()
    }

    public override func pointerMoved(x: Int, y: Int) {
        guard isSelecting else { return }
        model.move(to: position(x), extending: true)
        redraw()
    }

    public override func pointerUp(x: Int, y: Int) {
        isSelecting = false
        if !isSecret { form?.context.clipboard.copy(model.selectedText, to: .primary) }
    }

    public override func pasteRequest(x: Int, y: Int, time: Time) {
        model.move(to: position(x))
        form?.context.clipboard.paste(.primary, time: time) { [weak self] in self?.insert($0) }
    }

    private func insert(_ text: String) {
        model.insert(String(text.split(whereSeparator: \.isNewline).first ?? ""))
        redraw()
        onChange()
    }

    public override func key(_ key: FormKey) -> Bool {
        let old = model.characters
        switch key.symbol {
        case .left: model.moveLeft(extending: key.isShift)
        case .right: model.moveRight(extending: key.isShift)
        case .home: model.move(to: 0, extending: key.isShift)
        case .end: model.move(to: model.characters.count, extending: key.isShift)
        case .backspace: model.deleteBackward()
        case .delete: model.deleteForward()
        default:
            if isSecret, key.command == "c" || key.command == "x" { return true }
            if let command = key.command, TextCommands.run(command, on: &model, form: form, paste: { [weak self] in self?.insert($0) }) { break }
            guard let typed = key.text else { return false }
            model.insert(typed)
        }
        redraw()
        if model.characters != old { onChange() }
        return true
    }

    public override func activate() -> Bool {
        onReturn?()
        return onReturn != nil
    }

    public func selectAll() {
        model.selectAll()
        redraw()
    }
}
