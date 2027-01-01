// dtpdm: the print setup dialog. With files it prints them; without, it
// keeps the setup for the printer (lpoptions).

import Foundation
import enum DtSvcCore.ShortCommand
import MotifControls
import MotifGraphics

/// Runs a program from PATH in the C locale and returns what it printed.
func execute(_ arguments: [String]) -> (status: Int32, output: String) {
    var environment = ProcessInfo.processInfo.environment
    environment["LANG"] = "C"
    environment["LC_ALL"] = "C"
    // Not Foundation's Process: see ShortCommand.
    guard let first = arguments.first, let path = ShortCommand.find(first, environment: environment),
          let result = ShortCommand.run(path, Array(arguments.dropFirst()), capture: true, mergeErrors: true,
                                        environment: environment) else {
        return (127, "\(arguments.first ?? "") not found")
    }
    return (result.status ?? 0, result.text)
}

let program = (CommandLine.arguments.first as NSString?)?.lastPathComponent ?? "dtpdm"

var printer: String?, display: String?, files: [String] = []

var words = Array(CommandLine.arguments.dropFirst())[...]

while let word = words.popFirst() {
    switch word {
    case "-p", "-d": printer = words.popFirst()
    case "-display": display = words.popFirst()
    case "-h", "-help", "-?":
        print("Usage: \(program) [-p printer] [file ...]\n\nWithout files the setup is kept for the printer (lpoptions);\nwith files they are printed with it (lp).")
        exit(0)
    default: files.append(word)
    }
}

guard let app = PdmApp(display: display, name: "dtpdm", className: "Dtpdm") else {
    FileHandle.standardError.write(Data("\(program): unable to open display\n".utf8))
    exit(1)
}

app.start(printer: printer, files: files)
