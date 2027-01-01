import EDSGeometry
import DtPrintCore
import Foundation
import MotifControls
import MotifGraphics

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
