// dtpdm: the print setup dialog. With files it prints them; without, it
// keeps the setup for the printer (lpoptions).

import DtPdmCore
import Foundation
import MotifControls
import MotifDtSvc
import MotifGraphics

/// Runs a program from PATH in the C locale and returns what it printed.
func execute(_ arguments: [String]) -> (status: Int32, output: String) {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = arguments
    var environment = ProcessInfo.processInfo.environment
    environment["LANG"] = "C"
    environment["LC_ALL"] = "C"
    process.environment = environment
    process.standardOutput = pipe
    process.standardError = pipe
    process.standardInput = FileHandle.nullDevice
    do { try process.run() } catch { return (127, "\(arguments[0]) not found") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

/// What the dialog needs to know about a printer.
struct PrinterFacts {
    var setup: PrintSetup
    var sizes: [String]
    var trays: [String]

    static func read(_ name: String) -> PrinterFacts {
        let options = PrinterOption.parse(execute(["lpoptions", "-p", name, "-l"]).output)
        var setup = PrintSetup(printer: name, saved: execute(["lpoptions", "-p", name]).output)
        let sizes = options.first { $0.key == "PageSize" }
        let trays = options.first { $0.key == "InputSlot" }
        if setup.pageSize.isEmpty { setup.pageSize = sizes?.current ?? "" }
        return PrinterFacts(setup: setup, sizes: sizes?.choices ?? PrinterOption.standardSizes, trays: trays?.choices ?? [])
    }
}

final class SetupWindow: FormWindow {
    private unowned let app: PdmApp
    private let printers: [String]
    private let files: [String]
    private var facts: PrinterFacts
    private let printerMenu: FormOptionMenu, copies: FormField, orientation: FormOptionMenu, plex: FormOptionMenu
    private let size: FormOptionMenu, tray: FormOptionMenu, banner: FormCheckBox

    init(_ app: PdmApp, printers: [String], printer: String, files: [String]) {
        self.app = app
        self.printers = printers
        self.files = files
        facts = PrinterFacts.read(printer)
        let width = 440, left = 150, fieldWidth = width - left - 16
        func row(_ index: Int) -> PixelRect { PixelRect(x: left, y: 16 + index * 36, width: fieldWidth, height: 26) }
        printerMenu = FormOptionMenu(row(0), printers, selected: printers.firstIndex(of: printer) ?? 0)
        copies = FormField(PixelRect(x: left, y: 52, width: 70, height: 26), "\(facts.setup.copies)", maximumLength: 4)
        orientation = FormOptionMenu(row(2), PrintSetup.Orientation.allCases.map(\.label))
        plex = FormOptionMenu(row(3), PrintSetup.Plex.allCases.map(\.label))
        size = FormOptionMenu(row(4), ["Default"])
        tray = FormOptionMenu(row(5), ["Auto-select"])
        banner = FormCheckBox(PixelRect(x: left, y: 16 + 6 * 36 + 2, width: fieldWidth, height: 22), "Banner Page", isOn: false)
        let title = files.isEmpty ? "Print Setup" : "Print"
        super.init(app.forms, title: title, width: width, height: 16 + 7 * 36 + 60)
        for (index, label) in ["Printer:", "Copies:", "Orientation:", "Two-Sided:", "Page Size:", "Paper Tray:"].enumerated() {
            add(FormLabel(PixelRect(x: 16, y: 20 + index * 36, width: left - 20, height: 18), label))
        }
        [printerMenu, copies, orientation, plex, size, tray, banner].forEach { add($0) }
        printerMenu.onChange = { [unowned self] index in
            facts = PrinterFacts.read(self.printers[index])
            display(facts)
        }
        let buttonWidth = 92, gap = (width - 2 * buttonWidth) / 3
        add(FormButton(PixelRect(x: gap, y: surface.height - 40, width: buttonWidth, height: 25), files.isEmpty ? "OK" : "Print") { [unowned self] in
            accept()
        })
        add(FormButton(PixelRect(x: 2 * gap + buttonWidth, y: surface.height - 40, width: buttonWidth, height: 25), "Cancel") { app.quit() })
        defaultAction = { [unowned self] in accept() }
        cancelAction = { app.quit() }
        display(facts)
    }

    private func display(_ facts: PrinterFacts) {
        let setup = facts.setup
        copies.text = "\(setup.copies)"
        orientation.selected = PrintSetup.Orientation.allCases.firstIndex(of: setup.orientation) ?? 0
        plex.selected = PrintSetup.Plex.allCases.firstIndex(of: setup.plex) ?? 0
        size.replace(["Default"] + facts.sizes, selected: facts.sizes.firstIndex(of: setup.pageSize).map { $0 + 1 } ?? 0)
        tray.replace(["Auto-select"] + facts.trays, selected: facts.trays.firstIndex(of: setup.tray).map { $0 + 1 } ?? 0)
        tray.isEnabled = !facts.trays.isEmpty
        banner.isOn = setup.banner
        rename((files.isEmpty ? "Print Setup - " : "Print - ") + setup.printer)
    }

    private func accept() {
        guard let number = Int(copies.text.trimmingCharacters(in: .whitespaces)), number > 0 else {
            MessageForm(app.forms, owner: self, title: title, text: "The number of copies must be 1 or more.")
            return
        }
        var setup = facts.setup
        setup.copies = number
        setup.orientation = PrintSetup.Orientation.allCases[orientation.selected]
        setup.plex = PrintSetup.Plex.allCases[plex.selected]
        setup.pageSize = size.selected == 0 ? "" : facts.sizes[size.selected - 1]
        setup.tray = tray.selected == 0 ? "" : facts.trays[tray.selected - 1]
        setup.banner = banner.isOn
        let command = files.isEmpty ? setup.lpoptionsCommand : setup.lpCommand(files)
        app.inBackground({ execute(command) }, then: { [unowned self] result in
            if result.status == 0 { return app.quit() }
            MessageForm(app.forms, owner: self, title: title, text: result.output.isEmpty ? "\(command[0]) failed." : result.output)
        })
    }
}

final class PdmApp: DesktopProgram {
    private var window: SetupWindow?

    func start(printer: String?, files: [String]) {
        let printers = execute(["lpstat", "-v"]).output.split(separator: "\n").compactMap { line -> String? in
            guard line.hasPrefix("device for "), let colon = line.firstIndex(of: ":") else { return nil }
            return String(line[line.index(line.startIndex, offsetBy: 11)..<colon])
        }.sorted()
        let environment = ProcessInfo.processInfo.environment
        let systemDefault = execute(["lpstat", "-d"]).output.components(separatedBy: "destination: ").dropFirst().first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let chosen = printer ?? environment["LPDEST"] ?? environment["PRINTER"] ?? systemDefault ?? printers.first else {
            FileHandle.standardError.write(Data("dtpdm: there are no printers on this system\n".utf8))
            exit(1)
        }
        let window = SetupWindow(self, printers: printers.contains(chosen) ? printers : [chosen] + printers, printer: chosen, files: files)
        self.window = window
        window.show()
        run()
    }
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
