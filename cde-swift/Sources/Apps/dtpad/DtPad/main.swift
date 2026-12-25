import DtPadCore
import Foundation

var args = Array(CommandLine.arguments.dropFirst())
var exitAfter: Double?
var typeInto: String?
if let i = args.firstIndex(of: "-exit-after"), i + 1 < args.count { exitAfter = Double(args[i + 1]); args.removeSubrange(i...(i + 1)) }

let options: PadOptions
do { options = try PadOptions.parse(args) } catch PadOptions.ParseError.badOption(let o) {
    FileHandle.standardError.write(Data(PadOptions.usage(badOption: o, program: CommandLine.arguments[0]).utf8))
    exit(0)       // като Usage() в main.c
} catch {
    FileHandle.standardError.write(Data("dtpad: \(error)\n".utf8)); exit(2)
}

let session = PadSession(options: options)
if let f = options.fileName { session.load(f) }

guard let view = PadView(session: session) else { exit(1) }

// PanicSave при сигнал или загубена връзка с X сървъра (като в оригинала).
panicSessionForSignals = session
for sig in [SIGHUP, SIGTERM, SIGINT] {
    signal(sig) { _ in
        panicSessionForSignals?.panicSave()
        _exit(1)
    }
}
XSetIOErrorHandlerHook()

view.run(exitAfter: exitAfter)
if session.doc.modified, exitAfter != nil { session.panicSave() }
