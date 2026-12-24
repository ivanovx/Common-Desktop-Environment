import Foundation

/// One line of the window: a printer, one of its jobs, or the note that it
/// has none (DtWorkArea.C, DtPrinterIcon.C, DtPrtJobIcon.C).
public enum PrintRow: Equatable, Sendable {
    case printer(Printer, isOpen: Bool)
    case job(PrintJob)
    case empty(printer: String)

    public var printerName: String {
        switch self {
        case .printer(let printer, _): printer.name
        case .job(let job): job.printer
        case .empty(let name): name
        }
    }
}

/// What the window shows.
public struct PrintView: Equatable, Sendable {
    public var printers: [Printer] = []
    public var jobs: [String: [PrintJob]] = [:]
    public var settings = PrintSettings()
    /// Print Manager shows every printer; otherwise one, always open.
    public var showsAll = false
    public var user = ""

    public init(printers: [Printer] = [], jobs: [String: [PrintJob]] = [:], settings: PrintSettings = PrintSettings(),
                showsAll: Bool = false, user: String = "") {
        self.printers = printers
        self.jobs = jobs
        self.settings = settings
        self.showsAll = showsAll
        self.user = user
    }

    public func isOpen(_ printer: String) -> Bool { !showsAll || settings.open.contains(printer) }

    public var visiblePrinters: [Printer] { printers.filter { !showsAll || !settings.hidden.contains($0.name) } }

    /// The jobs of a printer that are shown: perhaps only the user's.
    public func shownJobs(_ printer: String) -> [PrintJob] {
        let all = jobs[printer] ?? []
        return settings.onlyMine ? all.filter { $0.user == user } : all
    }

    public var rows: [PrintRow] {
        var rows: [PrintRow] = []
        for printer in visiblePrinters {
            let open = isOpen(printer.name)
            rows.append(.printer(printer, isOpen: open))
            guard open else { continue }
            let shown = shownJobs(printer.name)
            rows += shown.isEmpty ? [.empty(printer: printer.name)] : shown.map(PrintRow.job)
        }
        return rows
    }

    /// The information line under the printers (`DtApp::UpdateStatusLine`).
    public var statusLine: String {
        if showsAll {
            let hidden = printers.count - visiblePrinters.count
            return "\(printers.count) Printers \(hidden) Hidden"
        }
        guard let printer = printers.first else { return "" }
        let count = shownJobs(printer.name).count
        return settings.onlyMine ? "Showing only my jobs: \(count) Jobs" : "\(count) Jobs"
    }

    /// "Find": the jobs whose names match, in the order of the printers (DtFindD.C).
    public func find(_ text: String, ignoreCase: Bool, exact: Bool, onlyMine: Bool) -> [PrintJob] {
        let options: String.CompareOptions = ignoreCase ? [.caseInsensitive] : []
        return printers.flatMap { jobs[$0.name] ?? [] }.filter { job in
            if onlyMine, job.user != user { return false }
            if text.isEmpty { return true }
            return exact ? job.name.compare(text, options: options) == .orderedSame : job.name.range(of: text, options: options) != nil
        }
    }
}
