// Fonts, windows and the start of the session.

import CCairo
import CDEGeometry
import DtStyleCore
import DtSvcCore
import MotifControls
import MotifDtSvc
import MotifGraphics

/// Font.c
final class FontDialog: StyleDialog {
    private static let sample = "AaBbCcDdEeFfGg0123456789"
    private var choices = FontChoice.standard
    private var old: Int?
    private var hasWarned = false
    private let sizes = FormList(PixelRect(x: margin, y: 34, width: 76, height: 148), [])
    private let preview = FormCanvas(PixelRect(x: 104, y: 34, width: 402, height: 130))

    init(_ app: StyleApp) {
        super.init(app, .font, width: 520, height: 180)
        add(FormLabel(PixelRect(x: margin, y: 12, width: 76, height: 17), "Size", bold: true))
        add(FormLabel(PixelRect(x: 104, y: 12, width: 200, height: 17), "Preview", bold: true))
        add(sizes).onChange = { [unowned self] _ in preview.redraw() }
        add(preview).onDraw = { [unowned self] cairo, _ in drawPreview(cairo) }
    }

    override func load() {
        choices = FontChoice.choices { app.resource($0) }
        old = FontChoice.index(in: choices, systemFont: app.resource("systemFont"), userFont: app.resource("userFont"))
        let hasFont = app.resource("userFont") != nil
        sizes.replace(choices.enumerated().map { index, choice in choice.pixelSize.map(String.init) ?? "\(index + 1)" },
                      selected: [old ?? min(FontChoice.defaultIndex, choices.count - 1)])
        // With no font set the session has its default, which is in the list.
        guard old == nil, hasFont, !hasWarned else { return }
        hasWarned = true
        app.mailbox.post { [weak self] in
            self?.inform("The font that is currently used for your desktop is not available in the Size list. If a new font is selected "
                + "and applied, you will not be able to return to the current font using the Style Manager - Font dialog.")
        }
    }

    override func apply() -> Bool {
        guard let row = sizes.selected.first, row != old else { return true }
        app.add(resources: choices[row].resources)
        app.session.set(.font, choices[row].resources)
        MessageForm(app.forms, owner: app.main, title: "Notice",
                    text: "The changes to fonts will show up in some applications the next time they are started. Other applications, "
                        + "such as file manager and application manager, will not show the font changes until you Exit the desktop "
                        + "and then log back in.")
        return true
    }

    private func drawPreview(_ cairo: OpaquePointer) {
        let frame = preview.frame, style = ControlStyle.standard
        CairoDrawing.fill(cairo, frame, style.fieldBorder)
        CairoDrawing.fill(cairo, frame.insetBy(1, 1), style.fieldFill)
        let size = Double(sizes.selected.first.flatMap { choices[$0].pixelSize } ?? 14)
        var y = Double(frame.y + 8)
        for (name, family) in [("System", "Sans"), ("User", "Monospace")] {
            Controls.label(cairo, name, x: Double(frame.x + 10), y: y + 12, size: 11, color: style.disabledText)
            CairoDrawing.font(cairo, family, size: size)
            CairoDrawing.setSource(cairo, style.fieldText)
            CairoDrawing.showText(cairo, Self.sample, x: Double(frame.x + 10), y: y + 20 + size)
            y += 60
        }
    }
}
