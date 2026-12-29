import CDEGeometry
import DtControlCore
import MotifControls
import MotifGraphics
import MotifX11

extension ControlPanelWindow {
    func buildFonts() {
        section("Text size")
        paragraph("For the programs of the desktop, and through Xft.dpi for GTK, Qt and the browsers.")
        let percents = TextScale.percents
        let current = percents.indices.min { abs(percents[$0] - TextScale.percent) < abs(percents[$1] - TextScale.percent) } ?? 1
        option("Size", ["Small (90%)", "Normal", "Large (110%)", "Very large (125%)"], selected: current) { [app, unowned self] index in
            app.setTextSize(percent: percents[index])
            // This window shows the new size at once.
            app.scheduler.schedule("rebuild", after: 0) { [weak self] in self?.build() }
        }
        let sample = place(FormCanvas(PixelRect(x: Self.left, y: y, width: Self.contentWidth - 20, height: 116)))
        sample.onDraw = { [unowned sample] context, _ in
            let style = ControlStyle.standard, frame = sample.frame
            CairoDrawing.fill(context, frame, style.fieldBorder)
            CairoDrawing.fill(context, frame.insetBy(1, 1), style.fieldFill)
            var line = Double(frame.y) + 26
            for (text, size, bold) in [("The quick brown fox jumps over the lazy dog", 12.0, false),
                                       ("Pack my box with five dozen liquor jugs", 12, false),
                                       ("0123456789  AaBbCc", 12, true), ("Heading", 17, true)] {
                Controls.label(context, text, x: Double(frame.x + 12), y: line, size: size, bold: bold)
                line += 25
            }
        }
        y += 130
        paragraph("Programs that run already take the new size when they start again, the panel at the next login.")
        section("Other programs")
        paragraph("The fonts of the terminal and of Motif programs are chosen in the Style Manager.")
        buttons([("Fonts…", { [app] in app.style("font") })])
    }
}
