import Foundation

/// One appointment or to-do. Replaces the CSA entry with its attributes
/// (Summary, Start/End Date, Type, Classification, Status, Recurrence Rule,
/// Exception Dates, the four reminders, Show Time) that dtcm kept through
/// rpc.cmsd; here the entry lives in an iCalendar file.
public struct CalendarEntry: Equatable, Sendable {
    public enum Kind: String, Sendable { case appointment, todo }

    /// dtcm's "Privacy" option menu (CSA_CLASS_*).
    public enum Privacy: String, CaseIterable, Sendable {
        case timeAndText, timeOnly, nothing
        public var label: String {
            switch self {
            case .timeAndText: return "Others See Time And Text"
            case .timeOnly: return "Others See Time Only"
            case .nothing: return "Others See Nothing"
            }
        }
    }

    public enum Status: String, Sendable { case active, tentative, completed, cancelled }

    public struct Reminder: Equatable, Sendable {
        /// The four reminders of the appointment editor.
        public enum Kind: String, CaseIterable, Sendable { case beep, flash, popup, mail }
        public var kind: Kind
        /// Seconds before the start.
        public var lead: Int
        /// Mail recipient for `.mail`.
        public var mailTo: String
        public init(_ kind: Kind, lead: Int, mailTo: String = "") {
            self.kind = kind; self.lead = lead; self.mailTo = mailTo
        }
    }

    public var uid: String
    public var kind: Kind
    public var summary: String
    public var details: String
    public var start: Date
    /// nil: no end time (C "duration 0").
    public var end: Date?
    /// false: the editor's "No Time" / "All Day" — the time is not shown.
    public var showsTime: Bool
    public var status: Status
    public var privacy: Privacy
    public var repeats: Repeat
    /// Total number of occurrences; nil repeats forever.
    public var count: Int?
    /// Last day of the series (inclusive); used when `count` is nil.
    public var until: Date?
    /// Start times of occurrences that were deleted from the series.
    public var exceptions: [Date]
    public var reminders: [Reminder]
    public var author: String

    public init(uid: String = UUID().uuidString, kind: Kind = .appointment, summary: String,
                details: String = "", start: Date, end: Date? = nil, showsTime: Bool = true,
                status: Status = .active, privacy: Privacy = .timeAndText,
                repeats: Repeat = .once, count: Int? = nil, until: Date? = nil,
                exceptions: [Date] = [], reminders: [Reminder] = [], author: String = "") {
        self.uid = uid; self.kind = kind; self.summary = summary; self.details = details
        self.start = start; self.end = end; self.showsTime = showsTime; self.status = status
        self.privacy = privacy; self.repeats = repeats; self.count = count; self.until = until
        self.exceptions = exceptions; self.reminders = reminders; self.author = author
    }

    public var duration: TimeInterval { end.map { max(0, $0.timeIntervalSince(start)) } ?? 0 }

    /// The first line of the summary: what the views show (C: the "what"
    /// text up to the first newline).
    public var title: String {
        String(summary.split(separator: "\n", omittingEmptySubsequences: false).first ?? "")
    }

    // MARK: occurrences

    /// Start times of the occurrences that begin in [from, to).
    public func occurrences(from: Date, to: Date, calendar: Calendar = .current) -> [Date] {
        Series(entry: self, calendar: calendar).starts(from: from, to: to)
    }

    /// Occurrences that overlap [from, to): a long appointment that started
    /// before `from` is also shown on the day it ends.
    public func overlapping(from: Date, to: Date, calendar: Calendar = .current) -> [Date] {
        let series = Series(entry: self, calendar: calendar)
        return series.starts(from: from.addingTimeInterval(-duration), to: to).filter {
            $0 >= from || $0.addingTimeInterval(duration) > from
        }
    }

    /// Whether `date` is one occurrence of the series.
    public func occurs(at date: Date, calendar: Calendar = .current) -> Bool {
        occurrences(from: date, to: date.addingTimeInterval(1), calendar: calendar).contains(date)
    }

    /// The occurrence number of `date` (0 = first), as the C "Delete
    /// Forward" and the callog exceptions count them.
    public func ordinal(of date: Date, calendar: Calendar = .current) -> Int? {
        Series(entry: self, calendar: calendar).ordinal(of: date)
    }

    /// The start of occurrence `n` (0 = first), skipped ones included.
    public func occurrence(_ n: Int, calendar: Calendar = .current) -> Date? {
        Series(entry: self, calendar: calendar).nth(n)
    }

    /// The last occurrence, or nil when the series has no end.
    public func lastOccurrence(calendar: Calendar = .current) -> Date? {
        Series(entry: self, calendar: calendar).last()
    }

    /// Removes one occurrence: an exception for a series, nothing left for a
    /// single entry (returns false then; the caller deletes the entry).
    public mutating func exclude(_ date: Date) -> Bool {
        guard repeats != .once else { return false }
        if !exceptions.contains(date) { exceptions.append(date); exceptions.sort() }
        return true
    }

    /// "Delete Forward": ends the series before `date`. Returns false when
    /// nothing would be left.
    public mutating func end(before date: Date, calendar: Calendar = .current) -> Bool {
        guard let n = ordinal(of: date), n > 0 else { return false }
        count = n
        until = nil
        return true
    }
}
