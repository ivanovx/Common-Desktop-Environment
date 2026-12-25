// dtprintinfo: Print Manager, the printers and their jobs.

import DtPrintCore
import DtSvcCore
import DtwmCore
import Foundation
import MotifControls
import MotifDesktop
import MotifDtSvc

final class PrintApp: DesktopProgram {
    let system = PrintSystem()
    private var window: PrintWindow?
    private var cache: DesktopIconCache!
    private var choice = PrinterChoice.all
    private(set) var isLoading = true
    private var isRefreshing = false
    let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
    private var directories: [String] = []

    var iconFolder: String { directories.first ?? home }

    func start(_ arguments: [String]) {
        var settings = PrintSettings()
        if let index = arguments.firstIndex(of: "-session"), index + 1 < arguments.count,
           let path = sessionFile(arguments[index + 1]), let text = try? String(contentsOfFile: path, encoding: .utf8) {
            overrides = text
        }
        let user = ProcessInfo.processInfo.environment["USER"] ?? NSUserName()
        directories = [home + "/.dt/icons", CDEPaths.configuration + "/appconfig/icons/C", CDEPaths.installation + "/appconfig/icons/C"]
        cache = DesktopIconCache(cdeIconDirectories: directories)

        // Which printers: decided once the system has been asked.
        let showsAll = arguments.contains("-all")
        settings = PrintSettings(resource: { [unowned self] in resource($0) })
        let view = PrintView(settings: settings, showsAll: showsAll, user: user)
        let window = PrintWindow(self, view: view, title: showsAll ? "Print Manager" : "Printer Jobs")
        self.window = window
        let words = [CommandLine.arguments.first ?? "dtprintinfo"] + arguments.removingSession()
        setCommand(words, of: window)
        savesSession(of: window, arguments: arguments.removingSession()) { [unowned window] in window.view.settings.sessionText }
        window.show()

        let environment = environment
        inBackground({ [system] in
            (system.printers(), system.defaultPrinter())
        }, then: { [unowned self] printers, systemDefault in
            guard let chosen = PrinterChoice.choose(arguments: arguments, environment: environment, systemDefault: systemDefault ?? printers.first?.name) else {
                isLoading = false
                window.update(window.view)
                MessageForm(forms, owner: window, title: window.title, text: "There are no printers on this system.")
                return
            }
            choice = chosen
            var view = window.view
            view.settings = PrintSettings(resource: { [unowned self] in resource($0) }, printers: printers.map(\.name))
            if case .one(let name) = chosen {
                view.printers = printers.filter { $0.name == name }
                if view.printers.isEmpty { view.printers = [Printer(name: name)] }
                window.rename("\(printers.first { $0.name == name }.map { printerLabel($0.name) } ?? name) - Printer Jobs")
            } else {
                view.printers = printers
            }
            isLoading = false
            window.update(view)
            refresh()
        })
        run()
    }

    // MARK: updates

    /// Asks the system for the state of the printers and the jobs of the
    /// open ones, then again after the interval (`UpdatePrintJobs`).
    func refresh() {
        guard let window, !isRefreshing else { return }
        isRefreshing = true
        let view = window.view, choice = choice
        let open = view.visiblePrinters.map(\.name).filter { view.isOpen($0) }
        inBackground({ [system] () -> ([Printer], [String: [PrintJob]]) in
            var printers = system.printers()
            if case .one(let name) = choice { printers = printers.filter { $0.name == name } }
            var jobs: [String: [PrintJob]] = [:]
            for name in open { jobs[name] = system.jobs(of: name) }
            return (printers, jobs)
        }, then: { [unowned self] printers, jobs in
            isRefreshing = false
            var view = window.view
            if !printers.isEmpty { view.printers = printers }
            view.jobs = jobs
            window.update(view)
            scheduler.schedule("refresh", after: TimeInterval(view.settings.interval)) { [unowned self] in refresh() }
        })
    }

    func change(_ settings: PrintSettings) {
        guard let window else { return }
        var view = window.view
        view.settings = settings
        window.update(view)
        // Newly opened printers need their jobs; the interval starts anew.
        refresh()
    }

    /// The jobs of every printer that is shown.
    func allJobs(_ done: @escaping ([String: [PrintJob]]) -> Void) {
        guard let window else { return }
        let names = window.view.visiblePrinters.map(\.name)
        inBackground({ [system] in
            Dictionary(uniqueKeysWithValues: names.map { ($0, system.jobs(of: $0)) })
        }, then: done)
    }

    func cancel(_ jobs: [PrintJob], owner: FormWindow) {
        inBackground({ [system] in jobs.compactMap { system.cancel($0) } }, then: { [unowned self] errors in
            if !errors.isEmpty {
                MessageForm(forms, owner: owner, title: "Print Manager - Error", text: errors.joined(separator: "\n"))
            }
            refresh()
        })
    }

    // MARK: printers' actions

    func printerAction(_ name: String) -> PrinterAction {
        for path in [PrinterAction.userPath(home: home, queue: name),
                     PrinterAction.systemPath(configuration: CDEPaths.configuration, language: environment["LANG"], queue: name)] {
            if let text = try? String(contentsOfFile: path, encoding: .utf8), let action = PrinterAction(queue: name, text: text) { return action }
        }
        return PrinterAction(queue: name)
    }

    private var labels: [String: PrinterAction] = [:]

    func printerLabel(_ name: String) -> String { cachedAction(name).label }
    func printerIcon(_ name: String) -> String { cachedAction(name).icon + "|printer|Fpprnt" }

    private func cachedAction(_ name: String) -> PrinterAction {
        if let action = labels[name] { return action }
        let action = printerAction(name)
        labels[name] = action
        return action
    }

    /// The user's copy of the printer's action (`DtPrtProps::Apply`), and
    /// the file that stands for the printer.
    func store(_ action: PrinterAction, owner: FormWindow) {
        let path = PrinterAction.userPath(home: home, queue: action.queue)
        let printerFile = PrinterAction.printerFile(home: home, queue: action.queue)
        do {
            for directory in [(path as NSString).deletingLastPathComponent, (printerFile as NSString).deletingLastPathComponent] {
                try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            }
            try action.text().write(toFile: path, atomically: true, encoding: .utf8)
            if !FileManager.default.fileExists(atPath: printerFile) {
                FileManager.default.createFile(atPath: printerFile, contents: Data(), attributes: [.posixPermissions: 0o755])
            }
        } catch {
            MessageForm(forms, owner: owner, title: "Print Manager - Error", text: "Could not write\n   \(path)")
            return
        }
        labels[action.queue] = action
        actions.invoke("ReloadActions")
        window?.update(window!.view)
    }

    func icon(_ key: String, size: Int, loaded: @escaping () -> Void) -> OpaquePointer? {
        if let surface = cache.surface(for: key, size: size) { return surface }
        cache.preload([key], sizes: [size], deliver: { [mailbox] in mailbox.post($0) }, completion: loaded)
        return nil
    }
}

extension Array where Element == String {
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

/// `-populate`: the actions of every printer in /etc/dt/appconfig/types (root only).
func populate(_ program: String) -> Int32 {
    guard getuid() == 0 else {
        FileHandle.standardError.write(Data("\(program): Only the root user can use the -populate option.\n".utf8))
        return 1
    }
    let language = ProcessInfo.processInfo.environment["LANG"]
    for printer in PrintSystem().printers() {
        let path = PrinterAction.systemPath(configuration: CDEPaths.configuration, language: language, queue: printer.name)
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        guard ((attributes?[.size] as? NSNumber)?.intValue ?? 0) == 0 else { continue }
        do {
            try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try PrinterAction(queue: printer.name).text().write(toFile: path, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
        } catch {
            FileHandle.standardError.write(Data("\(program): cannot write \(path)\n".utf8))
        }
    }
    return 0
}

let program = (CommandLine.arguments.first as NSString?)?.lastPathComponent ?? "dtprintinfo"
let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "-help" || arguments.first == "-?" {
    let queues = PrintSystem().printers().map { "\t \($0.name)" }.joined(separator: "\n")
    print("""
        dtprintinfo

            Starting dtprintinfo without any options, shows the LPDEST
            printer or the system default if LPDEST is not set.

        dtprintinfo -p <printer>

            To see a specific printer, use the -p option and one of
            the following print queue names:

        \(queues)

        dtprintinfo -all

            To see all printers, use the -all option.

        dtprintinfo -populate

            The -populate option is available only for root.  This
            option creates default printer actions for all printers
            in /etc/dt/appconfig/types/LANG.  If LANG is not defined,
            the actions are created in /etc/dt/appconfig/types/C.

        """)
    exit(0)
}
if arguments.first == "-populate" { exit(populate(program)) }
var display: String?
if let index = arguments.firstIndex(of: "-display"), index + 1 < arguments.count { display = arguments[index + 1] }
guard let app = PrintApp(display: display, name: "dtprintinfo", className: "Dtprintinfo") else {
    FileHandle.standardError.write(Data("\(program): unable to open display\n".utf8))
    exit(1)
}
app.start(arguments)
