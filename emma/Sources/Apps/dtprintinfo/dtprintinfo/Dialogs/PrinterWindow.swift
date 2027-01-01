import CCairo
import EDSGeometry
import DtPrintCore
import Foundation
import MotifControls
import MotifGraphics

/// "Printer Properties": label, icon and description of the printer's
/// action, and the state of the queue (DtPrtProps.C).
final class PrinterWindow: PrintDialog {
    @discardableResult
    init(_ app: PrintApp, owner: PrintWindow, printer: Printer) {
        let width = 460, margin = 16
        var action = app.printerAction(printer.name)
        super.init(app.forms, title: "\(printer.name) - Printer Properties", width: width, height: 420, owner: owner)
        add(FormLabel(PixelRect(x: margin, y: 16, width: 110, height: 18), "Icon Label:"))
        let label = add(FormField(PixelRect(x: 130, y: 12, width: width - 130 - margin, height: 26), action.label))
        add(FormLabel(PixelRect(x: margin, y: 52, width: 110, height: 18), "Icons:"))
        let icons = add(FormCanvas(PixelRect(x: 130, y: 48, width: 160, height: 56)))
        icons.onDraw = { [unowned app, unowned icons] context, _ in
            var x = icons.frame.x + 10
            for size in [48, 32, 16] {
                if let surface = app.icon(action.icon + "|printer", size: size, loaded: { [weak icons] in icons?.redraw() }) {
                    cairo_set_source_surface(context, surface, Double(x), Double(icons.frame.y + (56 - size) / 2))
                    cairo_paint(context)
                }
                x += size + 8
            }
        }
        add(FormButton(PixelRect(x: 300, y: 62, width: width - 300 - margin, height: 25), "Find Set...") { [unowned self] in
            FileSelectionForm(app.forms, owner: self, title: "\(printer.name) - Find Set", filter: app.iconFolder + "/*.svg") { path in
                action.icon = path
                icons.redraw()
            }
        })
        add(FormLabel(PixelRect(x: margin, y: 116, width: width - 2 * margin, height: 18), "Description:"))
        let description = add(FormTextArea(PixelRect(x: margin, y: 136, width: width - 2 * margin, height: 70), action.description))
        let facts = [("Printer Queue:", printer.name), ("Device Name:", printer.deviceText),
                     ("Status:", printer.statusText.isEmpty ? "Up" : printer.statusText.joined(separator: " "))]
        for (row, (title, value)) in facts.enumerated() {
            add(FormLabel(PixelRect(x: margin, y: 222 + row * 26, width: 120, height: 18), title))
            add(FormLabel(PixelRect(x: 140, y: 222 + row * 26, width: width - 140 - margin, height: 18),
                          TextLayout.fit(value, width: width - 140 - margin, size: 12), bold: true))
        }
        let apply = { [unowned self] in
            action.label = label.text.trimmingCharacters(in: .whitespaces).isEmpty ? printer.name : label.text.trimmingCharacters(in: .whitespaces)
            action.description = description.text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
            app.store(action, owner: self)
        }
        buttons([("OK", { [unowned self] in apply(); close() }), ("Apply", apply), ("Cancel", { [unowned self] in close() })])
        cancelAction = { [unowned self] in close() }
        open(over: owner)
    }
}
