// dtcalc: the calculator of the desktop.

import CX11
import DtCalcCore
import DtwmCore
import Foundation
import MotifControls
import MotifDtSvc
import MotifX11

final class CalcApp: DesktopProgram {
    private var window: CalcWindow?
    private let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()

    func start(_ options: CalcOptions) {
        var options = options
        var session: ResourceDatabase?
        if let name = options.session, let path = sessionFile(name), let text = try? String(contentsOfFile: path, encoding: .utf8) {
            overrides = text
            session = ResourceDatabase(text)
        }
        options.apply(resource: resource)
        options.warnings.forEach { FileHandle.standardError.write(Data(($0 + "\n").utf8)) }
        var engine = CalcEngine()
        engine.set { $0 = options.settings }
        // `read_rcfiles`: home first, then the current directory.
        let directory = FileManager.default.currentDirectoryPath
        for path in Set([home + "/" + CalcDefinitions.fileName, directory + "/" + CalcDefinitions.fileName]).sorted(by: { a, _ in a.hasPrefix(home) }) {
            if let text = try? String(contentsOfFile: path, encoding: .utf8) { CalcDefinitions.read(text, into: &engine) }
        }
        if session != nil { CalcSession.restore(&engine, resource: resource) }
        if flag("keys") == true { engine.press("k") }

        let window = CalcWindow(self, engine: engine, menuBar: options.hasMenuBar && flag("postMenuBar") != false)
        self.window = window
        if let x = resource("x").flatMap({ Int($0) }), let y = resource("y").flatMap({ Int($0) }) { window.place(x: x, y: y) }
        let arguments = Array(CommandLine.arguments.dropFirst()).removingSession()
        setCommand([CommandLine.arguments.first ?? "dtcalc"] + arguments, of: window)
        savesSession(of: window, arguments: arguments) { [unowned self, unowned window] in
            let corner = window.position
            return CalcSession.text(window.engine, extra: [
                "showRegisters": window.showsRegisters ? "True" : "False", "keys": window.engine.showsKeys ? "True" : "False",
                "postMenuBar": options.hasMenuBar ? "True" : "False", "x": "\(corner.x)", "y": "\(corner.y)",
            ]) + "\n"
        }
        window.show()
        if flag("showRegisters") == true { window.toggleRegisters(financial: false) }
        run()
    }

    /// `write_rcfile`: the old line becomes a comment.
    func store(_ kind: CalcDefinitions.Kind, _ index: Int, _ definition: CalcEngine.Definition) {
        let path = CalcDefinitions.path(home: home, directory: FileManager.default.currentDirectoryPath)
        let old = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        do { try CalcDefinitions.changed(old, kind, index, definition).write(toFile: path, atomically: true, encoding: .utf8) } catch {
            FileHandle.standardError.write(Data("dtcalc: cannot write \(path): \(error.localizedDescription)\n".utf8))
        }
    }
}

private extension Array where Element == String {
    /// The session manager adds its own -session.
    func removingSession() -> [String] {
        var result: [String] = [], skip = false
        for word in self {
            if skip { skip = false; continue }
            if word == "-session" { skip = true; continue }
            result.append(word)
        }
        return result
    }
}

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
