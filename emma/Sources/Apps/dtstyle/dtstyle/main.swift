// dtstyle: colours, fonts, backdrop and the devices of the desktop.

import DtStyleCore
import Foundation

let program = CommandLine.arguments.first.map { ($0 as NSString).lastPathComponent } ?? "dtstyle"

func stop(_ text: String) -> Never {
    FileHandle.standardError.write(Data(text.utf8))
    exit(1)
}

let options: StyleOptions
do {
    options = try StyleOptions(Array(CommandLine.arguments.dropFirst()))
} catch {
    stop("\(program): \((error as? StyleOptions.Failure)?.text ?? "\(error)")\n\(StyleOptions.usage(program))")
}
if options.showsHelp {
    print(StyleOptions.usage(program), terminator: "")
    exit(0)
}
// The savers and other actions that run from here use the same display.
if let display = options.display { setenv("DISPLAY", display, 1) }
signal(SIGPIPE, SIG_IGN)
guard let app = StyleApp(display: options.display) else {
    stop("\(program): unable to open display \(options.display ?? ProcessInfo.processInfo.environment["DISPLAY"] ?? "")\n")
}
app.run(open: options.open)
