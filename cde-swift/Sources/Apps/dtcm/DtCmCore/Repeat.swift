import Foundation

/// The "Repeat" option menu of the appointment editor (misc.c, rfp.c).
public enum Repeat: Equatable, Hashable, Sendable {
    case once
    case daily
    case weekly
    case biweekly
    case monthlyByDate
    /// The weekday of the start in its week of the month; `last` repeats on
    /// the last such weekday (rfp.c asks for a start in the 4th week, and a
    /// 5th week is always last).
    case monthlyByWeekday(last: Bool)
    case yearly
    case monThruFri
    case monWedFri
    case tueThu
    case everyNthDay(Int)
    case everyNthWeek(Int)
    case everyNthMonth(Int)

    /// The menu labels from dtcm.msg, in menu order.
    public static let menu: [(String, Repeat)] = [
        ("One Time", .once), ("Daily", .daily), ("Weekly", .weekly),
        ("Every Two Weeks", .biweekly), ("Monthly By Date", .monthlyByDate),
        ("Monthly By Weekday", .monthlyByWeekday(last: false)), ("Yearly", .yearly),
        ("Monday Thru Friday", .monThruFri), ("Mon, Wed, Fri", .monWedFri),
        ("Tuesday, Thursday", .tueThu), ("Repeat Every...", .everyNthDay(2)),
    ]

    public var label: String {
        switch self {
        case .everyNthDay(let n): return "Every \(n) Days"
        case .everyNthWeek(let n): return "Every \(n) Weeks"
        case .everyNthMonth(let n): return "Every \(n) Months"
        case .monthlyByWeekday(true): return "Monthly By Weekday (Last)"
        default: return Repeat.menu.first { $0.1 == self }?.0 ?? ""
        }
    }

    /// The index in `menu` (the "Repeat Every..." entry for the nth kinds).
    public var menuIndex: Int {
        switch self {
        case .everyNthDay, .everyNthWeek, .everyNthMonth: return 10
        case .monthlyByWeekday: return 5
        default: return Repeat.menu.firstIndex { $0.1 == self } ?? 0
        }
    }

    /// Weekdays (1 = Sunday) of the fixed-weekday kinds.
    var weekdays: Set<Int>? {
        switch self {
        case .monThruFri: return [2, 3, 4, 5, 6]
        case .monWedFri: return [2, 4, 6]
        case .tueThu: return [3, 5]
        default: return nil
        }
    }

    /// Days between candidates for the kinds that step by days.
    var dayStep: Int? {
        switch self {
        case .daily: return 1
        case .weekly: return 7
        case .biweekly: return 14
        case .everyNthDay(let n): return max(1, n)
        case .everyNthWeek(let n): return 7 * max(1, n)
        case .monThruFri, .monWedFri, .tueThu: return 1
        default: return nil
        }
    }

    var monthStep: Int? {
        switch self {
        case .monthlyByDate, .monthlyByWeekday: return 1
        case .everyNthMonth(let n): return max(1, n)
        case .yearly: return 12
        default: return nil
        }
    }
}

/// Expands an entry into occurrence dates. Candidate `i` is the i-th step
/// from the start; some candidates do not exist (the 31st of a short month,
/// 29 February, a weekday outside the set) and are not counted, as the C
/// next_tick functions skip them.
struct Series {
    let entry: CalendarEntry
    let calendar: Calendar
    private let parts: DateComponents

    init(entry: CalendarEntry, calendar: Calendar) {
        self.entry = entry
        self.calendar = calendar
        parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday],
                                        from: entry.start)
    }

    /// The i-th candidate or nil when it does not exist.
    func candidate(_ i: Int) -> Date? {
        let r = entry.repeats
        if r == .once { return i == 0 ? entry.start : nil }
        if let step = r.dayStep {
            guard let date = calendar.date(byAdding: .day, value: i * step, to: entry.start) else { return nil }
            if let days = r.weekdays, !days.contains(calendar.component(.weekday, from: date)) { return nil }
            return date
        }
        guard let step = r.monthStep else { return nil }
        let total = (parts.month! - 1) + i * step
        let year = parts.year! + Int((Double(total) / 12).rounded(.down))
        let month = ((total % 12) + 12) % 12 + 1
        var c = DateComponents(year: year, month: month, hour: parts.hour, minute: parts.minute,
                               second: parts.second)
        if case .monthlyByWeekday(let last) = r {
            let weekday = parts.weekday!
            if last {
                guard let length = daysIn(year: year, month: month) else { return nil }
                c.day = length
                guard let end = calendar.date(from: c) else { return nil }
                let back = (calendar.component(.weekday, from: end) - weekday + 7) % 7
                c.day = length - back
            } else {
                let week = (parts.day! - 1) / 7
                c.day = 1
                guard let first = calendar.date(from: c) else { return nil }
                let ahead = (weekday - calendar.component(.weekday, from: first) + 7) % 7
                c.day = 1 + ahead + 7 * week
                guard let length = daysIn(year: year, month: month), c.day! <= length else { return nil }
            }
            return calendar.date(from: c)
        }
        guard let length = daysIn(year: year, month: month), parts.day! <= length else { return nil }
        c.day = parts.day
        return calendar.date(from: c)
    }

    private func daysIn(year: Int, month: Int) -> Int? {
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return nil }
        return calendar.range(of: .day, in: .month, for: date)?.count
    }

    /// Candidates per step never get skipped: candidate i is occurrence i.
    private var isDense: Bool {
        entry.repeats.weekdays == nil && entry.repeats.dayStep != nil
    }

    private var endDay: Date? {
        entry.until.map { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0))! }
    }

    /// Calls `body` with (occurrence number, start) in order until it
    /// returns false, the series ends, or a candidate passes `limit`.
    /// Exceptions are reported too; the callers filter them.
    func walk(from first: Int = 0, number: Int = 0, limit: Date, _ body: (Int, Date) -> Bool) {
        if entry.repeats == .once {
            if entry.start < limit { _ = body(0, entry.start) }
            return
        }
        var n = number
        var i = first
        var misses = 0
        let end = endDay
        while true {
            if let count = entry.count, n >= count { return }
            if let date = candidate(i) {
                misses = 0
                if date >= limit { return }
                if let end, date >= end { return }
                if !body(n, date) { return }
                n += 1
            } else {
                misses += 1
                if misses > 400 { return }   // a rule that never matches
            }
            i += 1
        }
    }

    /// Where a walk may start to reach `date` quickly: the candidate index
    /// and its occurrence number. Only exact when no candidate is skipped,
    /// or when the count does not matter.
    private func jump(to date: Date) -> (Int, Int) {
        guard date > entry.start else { return (0, 0) }
        let r = entry.repeats
        if let step = r.dayStep {
            let days = calendar.dateComponents([.day], from: entry.start, to: date).day ?? 0
            let i = max(0, days / step - 1)
            if isDense { return (i, i) }
            if entry.count == nil { return (i, 0) }
        } else if let step = r.monthStep, entry.count == nil {
            let months = calendar.dateComponents([.month], from: entry.start, to: date).month ?? 0
            return (max(0, months / step - 1), 0)
        }
        return (0, 0)
    }

    func starts(from: Date, to: Date) -> [Date] {
        var result: [Date] = []
        let (i, n) = jump(to: from)
        walk(from: i, number: n, limit: to) { _, date in
            if date >= from && !entry.exceptions.contains(date) { result.append(date) }
            return true
        }
        return result
    }

    func ordinal(of date: Date) -> Int? {
        var found: Int?
        walk(limit: date.addingTimeInterval(1)) { n, d in
            if d == date { found = n; return false }
            return true
        }
        return found
    }

    func nth(_ n: Int) -> Date? {
        var found: Date?
        walk(limit: .distantFuture) { k, d in
            if k == n { found = d; return false }
            return true
        }
        return found
    }

    func last() -> Date? {
        if entry.repeats == .once { return entry.start }
        guard entry.count != nil || entry.until != nil else { return nil }
        var found: Date?
        walk(limit: .distantFuture) { _, d in found = d; return true }
        return found
    }
}
