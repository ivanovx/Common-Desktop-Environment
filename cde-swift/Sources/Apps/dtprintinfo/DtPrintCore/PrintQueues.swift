import Foundation

/// A print queue (Queue.C).
public struct Printer: Equatable, Sendable {
    public var name: String
    /// The device or the URI of the queue.
    public var device = ""
    /// For a queue of another computer: the queue there and the computer.
    public var remote: (printer: String, server: String)? {
        get { remoteQueue.map { ($0, remoteServer) } }
        set { (remoteQueue, remoteServer) = (newValue?.printer, newValue?.server ?? "") }
    }
    private var remoteQueue: String?, remoteServer = ""
    /// `lpstat -a`: the queue takes jobs.
    public var isAccepting = true
    /// `lpstat -p`: the printer prints them.
    public var isEnabled = true

    public init(name: String, device: String = "") {
        self.name = name
        self.device = device
    }

    /// Something is wrong: the problem flag.
    public var hasProblem: Bool { !isAccepting || !isEnabled }

    /// "Printer Queue:" and "Device Name:" of the properties.
    public var deviceText: String {
        if let remote { return "\(remote.printer) on \(remote.server)" }
        return device
    }

    public var statusText: [String] {
        var lines: [String] = []
        if !isAccepting { lines.append("The \(name) printer queue is out of service.") }
        if !isEnabled { lines.append("The \(name) device is out of service.") }
        return lines
    }
}

/// A job in a queue (PrintJob.C).
public struct PrintJob: Equatable, Sendable {
    public var printer: String
    public var name: String
    public var number: String
    public var owner: String
    /// 1 for the job that prints now.
    public var position: Int
    public var date = "not available"
    public var time = "not available"
    public var size: String

    public init(printer: String, name: String, number: String, owner: String, position: Int, size: String) {
        self.printer = printer
        self.name = name
        self.number = number
        self.owner = owner
        self.position = position
        self.size = size
    }

    /// The owner without the computer: "ivan" for "ivan@host".
    public var user: String { String(owner.prefix { $0 != "@" }) }

    /// `cancel printer-number` (PrintJob::CancelJob).
    public var cancelCommand: [String] { ["cancel", "\(printer)-\(number)"] }
}

/// What lpstat and lpq print, in the C locale (PrintSubSys.C, Queue.C, ParseJobs.C).
public enum PrintOutput {
    /// `lpstat -v`: "device for NAME: URI", sorted by name.
    public static func printers(_ text: String) -> [Printer] {
        var result: [Printer] = []
        for line in text.split(separator: "\n") {
            guard line.hasPrefix("device for "), let colon = line.firstIndex(of: ":") else { continue }
            let name = line[line.index(line.startIndex, offsetBy: 11)..<colon].trimmingCharacters(in: .whitespaces)
            var printer = Printer(name: name, device: line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
            printer.remote = remote(printer.device)
            result.append(printer)
        }
        return result.sorted { $0.name < $1.name }
    }

    /// A network queue: ipp://server/printers/queue or lpd://server/queue.
    static func remote(_ uri: String) -> (printer: String, server: String)? {
        guard let url = URL(string: uri), let scheme = url.scheme, ["ipp", "ipps", "lpd", "http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        guard let queue = parts.last else { return nil }
        return (queue, host)
    }

    /// `lpstat -d`.
    public static func defaultPrinter(_ text: String) -> String? {
        for line in text.split(separator: "\n") {
            if let range = line.range(of: "system default destination: ") {
                let name = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
                return name.isEmpty ? nil : name
            }
        }
        return nil
    }

    /// `lpstat -a`: the names that do not accept requests.
    public static func notAccepting(_ text: String) -> Set<String> {
        Set(text.split(separator: "\n").compactMap { line in
            line.contains(" not accepting requests") ? String(line.prefix { $0 != " " }) : nil
        })
    }

    /// `lpstat -p`: the names of the printers that are disabled.
    public static func disabled(_ text: String) -> Set<String> {
        Set(text.split(separator: "\n").compactMap { line in
            guard line.hasPrefix("printer ") else { return nil }
            let words = line.split(separator: " ")
            return words.count > 2 && words[2] == "disabled" ? String(words[1]) : nil
        })
    }

    /// `lpq -P printer` of CUPS, LPRng and BSD lpd:
    ///
    ///     Rank    Owner   Job     File(s)                         Total Size
    ///     active  ivan    12      report final.pdf                123456 bytes
    ///     1st     root    13      (stdin)                         1024 bytes
    public static func jobs(_ text: String, printer: String) -> [PrintJob] {
        var result: [PrintJob] = [], hasPriority = false, inTable = false
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let words = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            if words.first == "Rank" {
                hasPriority = words.count > 1 && words[1] == "Pri"
                inTable = true
                continue
            }
            guard inTable, words.count >= (hasPriority ? 6 : 5) else { continue }
            // The size is "N bytes" at the end; the file name may hold spaces.
            var tail = words[...]
            if tail.last == "bytes" { tail = tail.dropLast() }
            guard let size = tail.last, Int(size) != nil else { continue }
            tail = tail.dropLast()
            var head = tail.dropFirst(hasPriority ? 2 : 1)
            guard let owner = head.popFirst(), let number = head.popFirst(), Int(number) != nil else { continue }
            let rank = words[0]
            let position = rank == "active" ? 1 : Int(rank.prefix { $0.isNumber }).map { $0 + 1 } ?? result.count + 1
            result.append(PrintJob(printer: printer, name: head.joined(separator: " "), number: number, owner: owner,
                                   position: position, size: size))
        }
        return result
    }

    /// `lpstat -o printer`: "printer-12  ivan  123456  Tue Dec 24 22:00:00 2026";
    /// the date and the time of each job.
    public static func times(_ text: String) -> [String: (date: String, time: String)] {
        var result: [String: (String, String)] = [:]
        for line in text.split(separator: "\n") {
            let words = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard words.count >= 4, let dash = words[0].lastIndex(of: "-") else { continue }
            let number = String(words[0][words[0].index(after: dash)...])
            let stamp = Array(words.dropFirst(3))
            guard let time = stamp.first(where: { $0.filter { $0 == ":" }.count == 2 }),
                  let month = stamp.firstIndex(where: isMonth) else { continue }
            // "Dec 24" in the C locale, "24 Dec" in others.
            let after = month + 1 < stamp.count ? stamp[month + 1] : "", before = month > 0 ? stamp[month - 1] : ""
            func isDay(_ word: String) -> Bool { Int(word).map { (1...31).contains($0) } ?? false }
            let day = isDay(after) ? after : isDay(before) ? before : ""
            let date = day.isEmpty ? stamp[month] : stamp[month] + " " + day
            result[number] = (date, time)
        }
        return result
    }

    static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    static func isMonth(_ word: String) -> Bool { months.contains(word) }

    /// The jobs with their dates from `lpstat -o`.
    public static func jobs(lpq: String, lpstat: String, printer: String) -> [PrintJob] {
        let stamps = times(lpstat)
        return jobs(lpq, printer: printer).map { job in
            var job = job
            if let stamp = stamps[job.number] { (job.date, job.time) = stamp }
            return job
        }
    }
}

/// Which printers the window shows (DtApp.C).
public enum PrinterChoice: Equatable {
    case all
    case one(String)

    /// `-p name`, else LPDEST or PRINTER, else the default of the system.
    public static func choose(arguments: [String], environment: [String: String], systemDefault: String?) -> PrinterChoice? {
        if arguments.contains("-all") { return .all }
        if let index = arguments.firstIndex(of: "-p"), index + 1 < arguments.count { return .one(arguments[index + 1]) }
        for name in ["LPDEST", "PRINTER"] {
            if let value = environment[name], !value.isEmpty { return .one(value) }
        }
        return systemDefault.map { .one($0) }
    }
}
