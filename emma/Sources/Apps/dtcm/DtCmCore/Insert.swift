import Foundation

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

    /// The entry of an appointment file, a to-do when its first line says so.
    public static func entry(ofAppointment content: String, text: DateText, now: Date = Date()) throws -> CalendarEntry {
        let f = fields(ofAppointment: content)
        var e = try entry(date: f["date"], start: f["start"], end: f["end"], repeats: f["repeat"], count: f["for"],
                          what: f["what"], text: text, now: now)
        if content.contains("** Calendar To Do Item **") { e.kind = .todo }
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
