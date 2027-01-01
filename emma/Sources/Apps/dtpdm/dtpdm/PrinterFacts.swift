import DtPdmCore
import enum DtSvcCore.ShortCommand
import MotifControls

/// What the dialog needs to know about a printer.
struct PrinterFacts {
    var setup: PrintSetup
    var sizes: [String]
    var trays: [String]

    static func read(_ name: String) -> PrinterFacts {
        let options = PrinterOption.parse(execute(["lpoptions", "-p", name, "-l"]).output)
        var setup = PrintSetup(printer: name, saved: execute(["lpoptions", "-p", name]).output)
        let sizes = options.first { $0.key == "PageSize" }
        let trays = options.first { $0.key == "InputSlot" }
        if setup.pageSize.isEmpty { setup.pageSize = sizes?.current ?? "" }
        return PrinterFacts(setup: setup, sizes: sizes?.choices ?? PrinterOption.standardSizes, trays: trays?.choices ?? [])
    }
}
