import EDSGeometry
import DtPrintCore
import Foundation
import MotifControls
import MotifGraphics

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
