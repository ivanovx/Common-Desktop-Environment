import Foundation

/// The text of dtcm_lookup and dtcm_delete (libDtCmP cm_tty.c).
public struct TerminalListing {
    public var text: DateText

    public init(text: DateText = DateText()) { self.text = text }

    /// Numbered appointments of a view, as cm_tty_lookup prints them.
    public func items(_ store: CalendarStore, view: String, date: Date) -> [CalendarStore.Item] {
        let (from, to) = text.span(of: view, around: date)
        return store.items(from: from, to: to, kind: .appointment).filter { $0.start >= from }
    }

    public func lookup(_ items: [CalendarStore.Item], view: String, date: Date) -> String {
        var out = ""
        var lastDay: Date?
        for (n, item) in items.enumerated() {
            let day = text.calendar.startOfDay(for: item.start)
            if day != lastDay { out += "\nAppointments for \(text.long(item.start)):\n" }
            lastDay = day
            var times = ""
            if item.entry.showsTime {
                let end = item.end.map { text.time(of: $0) } ?? ""
                let pad = String(repeating: " ", count: max(0, 7 - end.count)) + end
                times = text.time(of: item.start) + (end.isEmpty ? " " : "-") + pad + " "
            }
            let lines = item.entry.summary.split(separator: "\n", omittingEmptySubsequences: false).prefix(5)
            out += "\t" + String(format: "%3d", n + 1) + ") " + times + (lines.first.map(String.init) ?? "") + "\n"
            for line in lines.dropFirst() { out += "\t" + String(repeating: " ", count: 21) + line + "\n" }
            out += "\n"
        }
        if items.isEmpty {
            let (from, _) = text.span(of: view, around: date)
            out += "\nNo Appointments for \(text.long(from))\n\n"
        }
        return out
    }
}
