// dtcontrol: the Control Panel of the desktop. One runs for the session;
// a second one asks it on the bus to show the page and ends.

import CDEBus
import CDEVersion
import DtControlCore
import Foundation

let program = CommandLine.arguments.first.map { ($0 as NSString).lastPathComponent } ?? "dtcontrol"

func stop(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(1)
}

let usage = "Usage: \(program) [-display <display>] [-page <page>]\nPages: "
    + ControlPage.allCases.map(\.rawValue).joined(separator: " ")

var displayName: String?
var page = ControlPage.appearance
var arguments = CommandLine.arguments.dropFirst()
while let option = arguments.popFirst() {
    switch option {
    case "-display", "--display":
        guard let value = arguments.popFirst() else { stop(usage) }
        displayName = value
    case "-page", "--page":
        guard let value = arguments.popFirst(), let named = ControlPage(name: value) else { stop(usage) }
        page = named
    case "-version", "--version":
        print("\(program) (\(CDEVersion.title))\n\(CDECredits.text)")
        exit(0)
    case "-help", "--help", "-h":
        print(usage)
        exit(0)
    default:
        stop("\(program): unknown option \(option)\n\(usage)")
    }
}
if let displayName { setenv("DISPLAY", displayName, 1) }
signal(SIGPIPE, SIG_IGN)

// A Control Panel that runs already shows the page instead.
let bus = try? DesktopBus()
if let bus {
    let done = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var shown = false
    bus.request(DesktopOperation.controlPanel, file: page.rawValue, []) { result in
        if case .success = result { shown = true }
        done.signal()
    }
    if done.wait(timeout: .now() + 3) == .success, shown { exit(0) }
}

guard let app = ControlApp(display: displayName, bus: bus) else {
    stop("\(program): unable to open display \(displayName ?? ProcessInfo.processInfo.environment["DISPLAY"] ?? "")")
}
app.run(page: page)
