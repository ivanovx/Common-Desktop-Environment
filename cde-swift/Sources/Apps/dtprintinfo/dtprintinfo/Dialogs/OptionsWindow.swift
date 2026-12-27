import CDEGeometry
import DtPrintCore
import Foundation
import MotifControls
import MotifGraphics

/// "Set Options" (DtSetPref.C).
final class OptionsWindow: PrintDialog {
    @discardableResult
    init(_ app: PrintApp, owner: PrintWindow) {
        let width = 420, margin = 16, settings = owner.view.settings
        super.init(app.forms, title: "\(owner.title) - Set Options", width: width, height: 430, owner: owner)
        add(FormGroup(PixelRect(x: margin, y: 12, width: width - 2 * margin, height: 82), "Representation"))
        let kinds = PrintSettings.Representation.allCases
        let representation = add(FormRadioGroup(x: margin + 12, y: 42, width: width - 2 * margin - 24, kinds.map(\.label),
                                                selected: kinds.firstIndex(of: settings.representation) ?? 0, vertical: false))
        let labels = add(FormCheckBox(PixelRect(x: margin + 12, y: 102, width: 200, height: 22), "Show Labels", isOn: settings.showsLabels))
        add(FormGroup(PixelRect(x: margin, y: 132, width: width - 2 * margin, height: 56), "Jobs to Show"))
        let jobs = add(FormRadioGroup(x: margin + 12, y: 154, width: width - 2 * margin - 24, ["Only Mine", "Everyone's"],
                                      selected: settings.onlyMine ? 0 : 1, vertical: false))
        add(FormGroup(PixelRect(x: margin, y: 198, width: width - 2 * margin, height: 64), "Updates"))
        let interval = add(FormSlider(PixelRect(x: margin + 12, y: 222, width: width - 2 * margin - 24, height: 30),
                                      "Interval (in seconds)", range: PrintSettings.intervals, value: settings.interval, titleWidth: 150))
        add(FormGroup(PixelRect(x: margin, y: 272, width: width - 2 * margin, height: 80), "Status"))
        let flag = add(FormCheckBox(PixelRect(x: margin + 12, y: 294, width: 300, height: 22), "Problem Flag", isOn: settings.showsProblemFlag))
        let line = add(FormCheckBox(PixelRect(x: margin + 12, y: 320, width: 300, height: 22), "Information Line", isOn: settings.showsStatusLine))
        let apply = {
            var changed = owner.view.settings
            changed.representation = kinds[representation.selected]
            changed.showsLabels = labels.isOn
            changed.onlyMine = jobs.selected == 0
            changed.interval = interval.value
            changed.showsProblemFlag = flag.isOn
            changed.showsStatusLine = line.isOn
            app.change(changed)
        }
        buttons([("OK", { [unowned self] in apply(); close() }), ("Apply", apply), ("Cancel", { [unowned self] in close() })])
        defaultAction = { [unowned self] in apply(); close() }
        cancelAction = { [unowned self] in close() }
        open(over: owner)
    }
}
