import CDEText
import Foundation

/// The user's calendar file. Replaces rpc.cmsd and its callog: the entries
/// are kept in ~/.dt/calendars/<user>.ics and written whole on every change
/// (through a temporary file, so a crash never leaves half a calendar).
public final class CalendarStore {
    public let path: String
    public let name: String
    public private(set) var entries: [CalendarEntry] = []
    private let calendar: Calendar

    public init(path: String, name: String, calendar: Calendar = .current) {
        self.path = path; self.name = name; self.calendar = calendar
    }

    public static func defaultPath(user: String, home: String) -> String {
        home + "/.dt/calendars/" + user + ".ics"
    }

    /// The old server's log for `user`, if any (server/log.c).
    public static func callogPath(user: String, spool: String = "/var/spool/calendar") -> String {
        spool + "/callog." + user
    }

    /// Reads the file. When it does not exist yet and `importing` names an
    /// old callog, its entries become the first contents. Returns how many
    /// entries were imported.
    @discardableResult
    public func load(importing callog: String? = nil, author: String = "") throws -> Int {
        let fm = FileManager.default
        if fm.fileExists(atPath: path) {
            let text = try String(contentsOfFile: path, encoding: .utf8)
            entries = ICalendar.entries(text, calendar: calendar)
            return 0
        }
        entries = []
        guard let callog, let text = CalendarStore.read(callog) else { return 0 }
        entries = Callog.entries(text, author: author, calendar: calendar)
        if !entries.isEmpty { try save() }
        return entries.count
    }

    /// A text file in UTF-8, or Latin-1 as old callogs often were.
    public static func read(_ path: String) -> String? {
        (try? String(contentsOfFile: path, encoding: .utf8)) ?? (try? String(contentsOfFile: path, encoding: .isoLatin1))
    }

    /// Entries of a file to import: iCalendar, or an old callog.
    public static func entries(ofFile path: String, calendar: Calendar = .current) -> [CalendarEntry]? {
        guard let text = read(path) else { return nil }
        if text.contains("BEGIN:VCALENDAR") { return ICalendar.entries(text, calendar: calendar) }
        return Callog.entries(text, calendar: calendar)
    }

    public func save() throws {
        let fm = FileManager.default
        let dir = (path as NSString).deletingLastPathComponent
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let text = ICalendar.text(entries, name: name, calendar: calendar)
        let temp = path + ".new"
        try text.write(toFile: temp, atomically: false, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temp)
        if fm.fileExists(atPath: path) { try fm.removeItem(atPath: path) }
        try fm.moveItem(atPath: temp, toPath: path)
    }

    /// Adds entries read from another calendar file (iCalendar or callog).
    /// Entries whose UID is already present are replaced.
    @discardableResult
    public func merge(_ incoming: [CalendarEntry]) -> Int {
        for e in incoming { put(e) }
        return incoming.count
    }

    public func put(_ entry: CalendarEntry) {
        if let i = entries.firstIndex(where: { $0.uid == entry.uid }) { entries[i] = entry } else { entries.append(entry) }
    }

    public func remove(uid: String) {
        entries.removeAll { $0.uid == uid }
    }

    public func entry(uid: String) -> CalendarEntry? { entries.first { $0.uid == uid } }

    /// Deletes one occurrence, or the whole entry when it does not repeat.
    public func remove(uid: String, occurrence: Date) {
        guard var e = entry(uid: uid) else { return }
        if e.exclude(occurrence) { put(e) } else { remove(uid: uid) }
    }

    /// "Delete Forward": this occurrence and the ones after it.
    public func remove(uid: String, from occurrence: Date) {
        guard var e = entry(uid: uid) else { return }
        if e.end(before: occurrence, calendar: calendar) { put(e) } else { remove(uid: uid) }
    }

    /// One shown occurrence of an entry.
    public struct Item: Equatable {
        public var entry: CalendarEntry
        public var start: Date
        public init(entry: CalendarEntry, start: Date) { self.entry = entry; self.start = start }
        public var end: Date? { entry.end.map { start.addingTimeInterval($0.timeIntervalSince(entry.start)) } }
    }

    /// Occurrences overlapping [from, to), sorted by start time (C
    /// csa_list_entries with the range, then the client's sort).
    public func items(from: Date, to: Date, kind: CalendarEntry.Kind? = nil) -> [Item] {
        var result: [Item] = []
        for e in entries where kind == nil || e.kind == kind {
            for d in e.overlapping(from: from, to: to, calendar: calendar) { result.append(Item(entry: e, start: d)) }
        }
        return result.sorted {
            $0.start != $1.start ? $0.start < $1.start : $0.entry.title < $1.entry.title
        }
    }

    public func items(onDay day: Date, kind: CalendarEntry.Kind? = nil) -> [Item] {
        let start = calendar.startOfDay(for: day)
        return items(from: start, to: calendar.date(byAdding: .day, value: 1, to: start)!, kind: kind)
    }

    /// Entries whose summary contains `text`, between two dates (find.c).
    public func find(_ text: String, from: Date, to: Date) -> [Item] {
        items(from: from, to: to).filter { $0.entry.summary.containsIgnoringCase(text) }
    }
}
