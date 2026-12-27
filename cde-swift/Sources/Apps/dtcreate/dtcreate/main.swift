// dtcreate: Create Action, which makes desktop actions and datatypes.

import DtCreateCore
import DtSvcCore
import Foundation
import MotifControls
import MotifDtSvc

let program = (CommandLine.arguments.first as NSString?)?.lastPathComponent ?? "dtcreate"
var file: String?, display: String?
var arguments = Array(CommandLine.arguments.dropFirst())[...]
while let word = arguments.popFirst() {
    switch word {
    case "-?", "-h", "-help", "--help":
        FileHandle.standardError.write(Data("Usage: \(program) [<filename>] [-?]\n".utf8))
        exit(0)
    case "-display":
        display = arguments.popFirst()
    case "-session", "-s":
        _ = arguments.popFirst()
    default:
        if word.hasPrefix("-") {
            FileHandle.standardError.write(Data("Usage: \(program) [<filename>] [-?]\n".utf8))
            exit(1)
        }
        file = word
    }
}
guard let app = CreateApp(display: display, name: "dtcreate", className: "Dtcreate") else {
    FileHandle.standardError.write(Data("\(program): unable to open display\n".utf8))
    exit(1)
}
app.start(file: file)
