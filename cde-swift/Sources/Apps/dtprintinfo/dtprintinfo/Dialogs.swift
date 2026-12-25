import CCairo
import DtPrintCore
import Foundation
import MotifControls
import MotifGraphics

/// A dialog that lives until it is closed.
class PrintDialog: FormWindow {
    private var retained: PrintDialog?

    func open(over owner: FormWindow) {
        place(x: owner.position.x + 40, y: owner.position.y + 40)
        show()
        retained = self
    }

    func close() {
        hide()
        (defaultAction, cancelAction) = ({}, {})
        surface.destroy()
        retained = nil
    }

    /// Buttons in a row at the bottom.
    func buttons(_ items: [(String, () -> Void)]) {
        let width = 92, gap = (surface.width - items.count * width) / (items.count + 1)
        for (index, (label, action)) in items.enumerated() {
            add(FormButton(PixelRect(x: gap + index * (width + gap), y: surface.height - 40, width: width, height: 25), label, action: action))
        }
    }
}

/// "Properties" of a job (DtProps.C).
final class JobWindow: PrintDialog {
    @discardableResult
    init(_ context: FormContext, owner: PrintWindow, job: PrintJob) {
        let fields = [("Job Name:", job.name), ("Printer:", job.printer), ("Job Number:", job.number), ("Owner:", job.owner),
                      ("Position:", "\(job.position)"), ("Date:", job.date), ("Time:", job.time), ("Size:", job.size + " bytes")]
        super.init(context, title: "\(owner.title) - Properties", width: 380, height: 24 + fields.count * 24 + 56, owner: owner)
        for (row, (title, value)) in fields.enumerated() {
            add(FormLabel(PixelRect(x: 16, y: 16 + row * 24, width: 110, height: 18), title))
            add(FormLabel(PixelRect(x: 130, y: 16 + row * 24, width: 236, height: 18), TextLayout.fit(value, width: 236, size: 12), bold: true))
        }
        buttons([("Close", { [unowned self] in close() })])
        defaultAction = { [unowned self] in close() }
        cancelAction = { [unowned self] in close() }
        open(over: owner)
    }
}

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
            FileSelectionForm(app.forms, owner: self, title: "\(printer.name) - Find Set", filter: app.iconFolder + "/*.pm") { path in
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

/// "Find": jobs by name in every printer (DtFindD.C).
final class FindWindow: PrintDialog {
    private var found: [PrintJob] = []

    @discardableResult
    init(_ app: PrintApp, owner: PrintWindow) {
        let width = 480, margin = 16
        super.init(app.forms, title: "\(owner.title) - Find Print Jobs", width: width, height: 440, owner: owner)
        add(FormLabel(PixelRect(x: margin, y: 18, width: 130, height: 18), "Job Name:"))
        let name = add(FormField(PixelRect(x: 140, y: 14, width: width - 140 - margin, height: 26)))
        let mine = add(FormCheckBox(PixelRect(x: margin, y: 50, width: 150, height: 22), "Only my jobs", isOn: true))
        let ignoreCase = add(FormCheckBox(PixelRect(x: 170, y: 50, width: 140, height: 22), "Ignore case", isOn: true))
        let exact = add(FormCheckBox(PixelRect(x: 320, y: 50, width: 140, height: 22), "Exact match", isOn: false))
        let list = add(FormList(PixelRect(x: margin, y: 84, width: width - 2 * margin, height: 230), [], policy: .multiple))
        let note = add(FormLabel(PixelRect(x: margin, y: 320, width: width - 2 * margin, height: 18), ""))
        let goto = add(FormButton(PixelRect(x: margin, y: 344, width: 120, height: 25), "Goto") { [unowned self] in
            if let index = list.selected.min(), found.indices.contains(index) { owner.show(found[index]) }
        })
        add(FormButton(PixelRect(x: 150, y: 344, width: 160, height: 25), "Cancel Print Jobs") { [unowned self] in
            owner.cancel(list.selected.sorted().compactMap { found.indices.contains($0) ? found[$0] : nil })
        })
        // Every printer is searched, open or not (`DtFindD::StartCB`).
        let start = { [unowned self] in
            note.text = "Searching..."
            app.allJobs { [weak self] jobs in
                guard let self else { return }
                var view = owner.view
                view.jobs = jobs
                found = view.find(name.text.trimmingCharacters(in: .whitespaces), ignoreCase: ignoreCase.isOn, exact: exact.isOn,
                                  onlyMine: mine.isOn)
                list.replace(found.map { "\($0.name)    \($0.printer)    \($0.owner)    \($0.position)" }, selected: [])
                note.text = found.isEmpty ? "No matches were found." : "\(found.count) found"
            }
        }
        list.onActivate = { _ in goto.activate() }
        name.onReturn = start
        buttons([("Start Find", start), ("Close", { [unowned self] in close() })])
        cancelAction = { [unowned self] in close() }
        open(over: owner)
        focus(on: name)
    }
}
