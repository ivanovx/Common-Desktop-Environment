import Foundation

/// What dtcm_insert, dtcm_delete and dtcm_lookup share (cm_args in the C
/// tools): the options, and the calendar they open. A calendar is a user
/// name ("ivan" or "ivan@host": the host part is ignored, there is no
/// server any more) or the path of an .ics file.
public struct ToolOptions {
    public var calendar: String?
    public var date: String?
    public var view: String?
    public var what: String?
    public var start: String?
    public var end: String?
    public var repeats: String?
    public var count: String?
    public var file: String?
    public var bad: String?

    /// -c calendar -d date -v view -w what -s start -e end -r repeat -f for
    /// -a file. -t is the old name of -c.
    public init(_ args: [String]) {
        var i = 0
        while i < args.count {
            let a = args[i]
            let value: String? = i + 1 < args.count ? args[i + 1] : nil
            switch a {
            case "-c", "-t": calendar = value
            case "-d": date = value
            case "-v": view = value
            case "-w": what = value
            case "-s": start = value
            case "-e": end = value
            case "-r": repeats = value
            case "-f": count = value
            case "-a": file = value
            default: bad = a; return
            }
            if value == nil { bad = a; return }
            i += 2
        }
    }

    public static func user() -> String {
        ProcessInfo.processInfo.environment["USER"] ?? ProcessInfo.processInfo.environment["LOGNAME"] ?? "user"
    }

    /// The store for -c, loaded (importing the old callog the first time).
    /// $HOME, as the C tools used it (NSHomeDirectory reads the password file).
    public static var home: String { ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory() }

    public func store(home: String = ToolOptions.home) throws -> CalendarStore {
        let target = calendar ?? ToolOptions.user()
        if target.hasSuffix(".ics") || target.contains("/") {
            let s = CalendarStore(path: target, name: (target as NSString).lastPathComponent)
            try s.load()
            return s
        }
        let user = String(target.split(separator: "@").first ?? Substring(target))
        let s = CalendarStore(path: CalendarStore.defaultPath(user: user, home: home), name: user)
        try s.load(importing: CalendarStore.callogPath(user: user), author: user)
        return s
    }
}

/// dtcm_insert without the questions: builds the appointment from the
/// options (cm_tty_insert). The end defaults to one hour after the start.
public enum Insert {
    public enum Problem: Error, Equatable, CustomStringConvertible {
        case date(String), time(String), repeats(String), count(String), noWhat
        public var description: String {
            switch self {
            case .date(let s): return "Invalid Date specified: \(s)"
            case .time(let s): return "Invalid time specified: \(s)"
            case .repeats(let s): return "Invalid Repeat specified: \(s)"
            case .count(let s): return "Invalid For value specified: \(s)"
            case .noWhat: return "No What text specified"
            }
        }
    }

    public static func entry(date: String?, start: String?, end: String?, repeats: String?, count: String?,
                             what: String?, text: DateText, now: Date = Date()) throws -> CalendarEntry {
        guard let day = text.day(date ?? "", now: now) else { throw Problem.date(date ?? "") }
        guard let what, !what.isEmpty else { throw Problem.noWhat }
        var e = CalendarEntry(summary: what.replacingOccurrences(of: "\\n", with: "\n")
                                .trimmingCharacters(in: .newlines), start: day, author: ToolOptions.user())
        if let start, !start.isEmpty, start.lowercased() != "none" {
            guard let s = text.time(start) else { throw Problem.time(start) }
            e.start = text.at(day, seconds: s)
            if let end, !end.isEmpty {
                if end.lowercased() != "none" {
                    guard let t = text.time(end) else { throw Problem.time(end) }
                    var stop = text.at(day, seconds: t)
                    if stop < e.start { stop = text.calendar.date(byAdding: .day, value: 1, to: stop)! }
                    e.end = stop
                }
            } else {
                e.end = e.start.addingTimeInterval(3600)
            }
        } else {
            e.showsTime = false
        }
        if let repeats, !repeats.isEmpty {
            guard let r = text.repeatKind(repeats) else { throw Problem.repeats(repeats) }
            e.repeats = r
            if r != .once, let count, !count.isEmpty, count.lowercased() != "forever" {
                guard let n = Int(count), n > 0 else { throw Problem.count(count) }
                e.count = n
            }
            if case .monthlyByWeekday = r {
                e.repeats = .monthlyByWeekday(last: text.calendar.component(.day, from: e.start) > 28)
            }
        }
        return e
    }

    /// Appointment files (-a, the "appointment format" that dtcm mailed and
    /// dragged): "   Date: 12/24/26\n   Start: 9:00am\n   End: ...\n
    /// Repeat: ...\n   For: ...\n   What: text\n   continued" (dnd/cm_tty.c).
    public static func fields(ofAppointment text: String) -> [String: String] {
        var result: [String: String] = [:]
        var lastKey: String?
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let colon = line.firstIndex(of: ":"),
               ["date", "start", "end", "repeat", "for", "what", "duration"].contains(line[..<colon].lowercased()) {
                let key = line[..<colon].lowercased()
                result[key] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                lastKey = key
            } else if lastKey == "what", !line.isEmpty, !line.hasPrefix("**") {
                result["what"]! += "\n" + line
            } else if line.hasPrefix("**") { lastKey = nil }
        }
        return result
    }
}
