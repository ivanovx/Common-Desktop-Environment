// dtwelcome: the logo of the desktop, what it is and where to begin. The
// session starts it with -login, and then it shows only at the first one,
// unless the user wants it each time.

import EDSVersion
import DtWelcomeCore
import Foundation

let program = CommandLine.arguments.first.map { ($0 as NSString).lastPathComponent } ?? "dtwelcome"

func stop(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(1)
}

let usage = "Usage: \(program) [-display <display>] [-login]"
var displayName: String?
var atLogin = false
var arguments = CommandLine.arguments.dropFirst()
while let option = arguments.popFirst() {
    switch option {
    case "-display", "--display":
        guard let value = arguments.popFirst() else { stop(usage) }
        displayName = value
    case "-login", "--login": atLogin = true
    case "-version", "--version":
        print("\(program) (\(EDSVersion.title))\n\(EDSCredits.text)")
        exit(0)
    case "-help", "--help", "-h":
        print(usage)
        exit(0)
    default: stop("\(program): unknown option \(option)\n\(usage)")
    }
}
let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
let state = WelcomeState(home: home)
if atLogin, !state.showsAtLogin { exit(0) }
if let displayName { setenv("DISPLAY", displayName, 1) }

guard let app = WelcomeApp(display: displayName, home: home, state: state) else {
    stop("\(program): unable to open display \(displayName ?? ProcessInfo.processInfo.environment["DISPLAY"] ?? "")")
}
app.run()
