import Foundation

/// Date and time text as dtcm reads and writes it (libDtCmP timeops.c,
/// getdate.y, format.c): dates "mm/dd/yy", times "HH:MMam" or 24-hour.
public struct DateText {
    public var calendar: Calendar
    /// The "Hour Display" property: 12 or 24.
    public var hours24: Bool

    public init(calendar: Calendar = .current, hours24: Bool = false) {
        self.calendar = calendar; self.hours24 = hours24
    }

    /// "12/24/26", "12/24/2026", "2026-12-24", "12.24.26" or "today",
    /// "tomorrow", "yesterday". Two-digit years are 1970...2069.
    public func day(_ text: String, now: Date = Date()) -> Date? {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased()
        let today = calendar.startOfDay(for: now)
        switch t {
        case "today", "": return today
        case "tomorrow": return calendar.date(byAdding: .day, value: 1, to: today)
        case "yesterday": return calendar.date(byAdding: .day, value: -1, to: today)
        default: break
        }
        let parts = t.split(whereSeparator: { "/-.".contains($0) }).map { Int($0) }
        guard parts.count == 3 || parts.count == 2, !parts.contains(nil) else { return nil }
        var y: Int, m: Int, d: Int
        if parts.count == 2 {
            (m, d) = (parts[0]!, parts[1]!)
            y = calendar.component(.year, from: now)
        } else if t.contains("-") && parts[0]! > 31 {
            (y, m, d) = (parts[0]!, parts[1]!, parts[2]!)
        } else {
            (m, d, y) = (parts[0]!, parts[1]!, parts[2]!)
        }
        if y < 100 { y += y < 70 ? 2000 : 1900 }
        guard (1...12).contains(m), d >= 1 else { return nil }
        let c = DateComponents(year: y, month: m, day: d)
        guard let date = calendar.date(from: c),
              calendar.component(.day, from: date) == d else { return nil }
        return date
    }

    /// Seconds after midnight: "9:30am", "9am", "12:00pm", "21:30", "0930".
    public func time(_ text: String) -> Int? {
        var t = text.trimmingCharacters(in: .whitespaces).lowercased()
        var half: String?
        for suffix in ["am", "pm", "a", "p"] where t.hasSuffix(suffix) {
            half = String(suffix.prefix(1)); t = String(t.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        var h: Int, m = 0
        if t.contains(":") {
            let p = t.split(separator: ":")
            guard p.count == 2, let a = Int(p[0]), let b = Int(p[1]) else { return nil }
            (h, m) = (a, b)
        } else {
            guard let v = Int(t), !t.isEmpty else { return nil }
            if t.count > 2 { (h, m) = (v / 100, v % 100) } else { h = v }
        }
        guard (0...59).contains(m) else { return nil }
        if let half {
            guard (1...12).contains(h) else { return nil }
            if half == "a" && h == 12 { h = 0 }
            if half == "p" && h != 12 { h += 12 }
        } else if !(0...23).contains(h) { return nil }
        return h * 3600 + m * 60
    }

    public func at(_ day: Date, seconds: Int) -> Date {
        calendar.date(byAdding: .second, value: seconds, to: calendar.startOfDay(for: day))!
    }

    /// format_time: "9:30am" or "09:30".
    public func time(of date: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        if hours24 { return String(format: "%02d:%02d", c.hour!, c.minute!) }
        let h = c.hour! % 12 == 0 ? 12 : c.hour! % 12
        return String(format: "%d:%02d%@", h, c.minute!, c.hour! < 12 ? "am" : "pm")
    }

    /// format_tick: "12/24/26".
    public func short(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%02d/%02d/%02d", c.month!, c.day!, c.year! % 100)
    }

    public static let monthNames = ["January", "February", "March", "April", "May", "June", "July",
                                    "August", "September", "October", "November", "December"]
    public static let dayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    /// cm_tty_format_header: "Thursday December 24, 2026".
    public func long(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        return "\(DateText.dayNames[c.weekday! - 1]) \(DateText.monthNames[c.month! - 1]) \(c.day!), \(c.year!)"
    }

    /// The days a lookup view spans (cm_tty_lookup): the day, its week from
    /// Sunday, or its month.
    public func span(of view: String, around date: Date) -> (Date, Date) {
        let day = calendar.startOfDay(for: date)
        let v = view.lowercased()
        if v.hasPrefix("week") {
            let back = calendar.component(.weekday, from: day) - 1
            let start = calendar.date(byAdding: .day, value: -back, to: day)!
            return (start, calendar.date(byAdding: .day, value: 7, to: start)!)
        }
        if v.hasPrefix("month") {
            let start = calendar.date(from: calendar.dateComponents([.year, .month], from: day))!
            return (start, calendar.date(byAdding: .month, value: 1, to: start)!)
        }
        return (day, calendar.date(byAdding: .day, value: 1, to: day)!)
    }

    /// A "Repeat" answer of dtcm_insert: a menu label, or "every N days".
    public func repeatKind(_ text: String) -> Repeat? {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased()
        if let m = Repeat.menu.first(where: { $0.0.lowercased() == t }) { return m.1 }
        let words = t.split(separator: " ")
        if words.count == 3, words[0] == "every", let n = Int(words[1]), n > 0 {
            if words[2].hasPrefix("day") { return .everyNthDay(n) }
            if words[2].hasPrefix("week") { return .everyNthWeek(n) }
            if words[2].hasPrefix("month") { return .everyNthMonth(n) }
        }
        switch t {
        case "once", "one time": return .once
        case "biweekly": return .biweekly
        case "monthly": return .monthlyByDate
        default: return nil
        }
    }
}
