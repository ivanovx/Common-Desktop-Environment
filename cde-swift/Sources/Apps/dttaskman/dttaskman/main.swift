// dttaskman: the Task Manager. The processes of the user and of root, and
// how much of the processors, the memory, the swap and the graphics card
// is in use. One runs for the session; a second one shows it and ends.

import CDEBus
import CDEVersion
import Foundation

let program = CommandLine.arguments.first.map { ($0 as NSString).lastPathComponent } ?? "dttaskman"
let usage = "Usage: \(program) [-display <display>]"

func stop(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(1)
}

var arguments = CommandLine.arguments.dropFirst()
while let option = arguments.popFirst() {
    switch option {
    case "-display", "--display":
        guard let value = arguments.popFirst() else { stop(usage) }
        setenv("DISPLAY", value, 1)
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
signal(SIGPIPE, SIG_IGN)

let bus = try? DesktopBus()
if let bus {
    let done = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var shown = false
    bus.request(DesktopOperation.taskManager, []) { result in
        if case .success = result { shown = true }
        done.signal()
    }
    if done.wait(timeout: .now() + 3) == .success, shown { exit(0) }
}

guard let app = TaskApp(bus: bus) else {
    stop("\(program): unable to open display \(ProcessInfo.processInfo.environment["DISPLAY"] ?? "")")
}
app.run()
