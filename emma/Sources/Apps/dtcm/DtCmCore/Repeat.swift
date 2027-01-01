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
