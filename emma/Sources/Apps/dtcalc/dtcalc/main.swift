// dtcalc: the calculator of the desktop.

import CX11
import DtCalcCore
import DtwmCore
import Foundation
import MotifControls
import MotifDtSvc
import MotifX11

let program = (CommandLine.arguments.first as NSString?)?.lastPathComponent ?? "dtcalc"
let options = CalcOptions(Array(CommandLine.arguments.dropFirst()))
if options.showsHelp {
    FileHandle.standardError.write(Data(CalcOptions.usage(program).utf8))
    exit(options.warnings.isEmpty ? 0 : 1)
}
guard let app = CalcApp(display: options.display, name: "dtcalc", className: "Dtcalc") else {
    FileHandle.standardError.write(Data("\(program): unable to open display\n".utf8))
    exit(1)
}
app.start(options)
