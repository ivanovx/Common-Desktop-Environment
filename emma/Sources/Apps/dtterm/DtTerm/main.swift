import CMemory
import DtTermSystem
import Foundation
import Glibc

func fail(_ message: String) -> Never {
    fputs("dtterm: \(message)\n", stderr)
    exit(EXIT_FAILURE)
}

let options = TerminalOptions(Array(CommandLine.arguments.dropFirst()))
if options.help {
    print(TerminalOptions.usage)
    exit(EXIT_SUCCESS)
}
if let name = options.display { _ = setenv("DISPLAY", name, 1) }
_ = setlocale(LC_CTYPE, "")

// Two malloc arenas are enough for the X thread and the PTY reader; the
// default (eight per core) keeps freed memory in each. The environment wins.
eds_limit_arenas(2)

guard let display = XOpenDisplay(nil) else { fail("cannot open X display") }
// A window that asked for the selection may vanish before it gets it.
_ = XSetErrorHandler { _, _ in 0 }
do {
    let app = try TerminalApp(display: display, settings: TerminalSettings(options, display: display))
    app.run()
} catch {
    fail("\(error)")
}
_ = XCloseDisplay(display)
