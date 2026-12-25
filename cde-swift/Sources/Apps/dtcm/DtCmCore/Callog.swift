import Foundation

/// Reads the callog files of rpc.cmsd (/var/spool/calendar/callog.<user>)
/// so that the old calendars can be imported. Both the version 4 format
/// (server/log.c: "(add "<ctime>" key: N what: ... )") and the version 5
/// format (an entrytable of attribute names and "hashedattributes") are
/// understood. "remove" records delete earlier entries with the same key.
public enum Callog {
    indirect enum Node: Equatable {
        case atom(String)
        case string(String)
        case list([Node])

        var text: String? {
            switch self {
            case .atom(let s), .string(let s): return s
            case .list: return nil
            }
        }
        var items: [Node] { if case .list(let l) = self { return l } else { return [] } }
    }

    // MARK: lexing (lexit.c)

    static func nodes(_ text: String) -> [Node] {
        var chars = Array(text.unicodeScalars)
        // Lines outside lists ("Version: 5", "**** start of log ... ****")
        // carry nothing to import.
        var i = 0
        var stack: [[Node]] = [[]]
        func push(_ n: Node) { stack[stack.count - 1].append(n) }
        while i < chars.count {
            let c = chars[i]
            switch c {
            case "(":
                stack.append([]); i += 1
            case ")":
                if stack.count > 1 { let l = stack.removeLast(); push(.list(l)) }
                i += 1
            case "\"":
                var s = String.UnicodeScalarView()
                i += 1
                while i < chars.count && chars[i] != "\"" {
                    if chars[i] == "\\" && i + 1 < chars.count {
                        i += 1
                        switch chars[i] {
                        case "n": s.append("\n")
                        case "t": s.append("\t")
                        case "r": s.append("\r")
                        case "e": s.append("\u{1b}")
                        case "0":
                            var v: UInt32 = 0, k = 0
                            while k < 3 && i + 1 < chars.count, let d = Int(String(chars[i + 1])), d < 8 {
                                v = v * 8 + UInt32(d); i += 1; k += 1
                            }
                            if v > 0, let u = Unicode.Scalar(v) { s.append(u) }
                        default: s.append(chars[i])
                        }
                    } else { s.append(chars[i]) }
                    i += 1
                }
                i += 1
                push(.string(String(s)))
            case ",":
                i += 1
            default:
                if c.properties.isWhitespace { i += 1; continue }
                var s = String.UnicodeScalarView()
                while i < chars.count, !chars[i].properties.isWhitespace, !"()\",".unicodeScalars.contains(chars[i]) {
                    s.append(chars[i]); i += 1
                }
                if stack.count > 1 { push(.atom(String(s))) }
            }
        }
        chars.removeAll()
        while stack.count > 1 { let l = stack.removeLast(); push(.list(l)) }
        return stack[0]
    }

    /// The keyword arguments of an "add" record: "key: N what: "..." ...".
    static func fields(_ items: ArraySlice<Node>) -> [String: Node] {
        var result: [String: Node] = [:]
        var it = items.makeIterator()
        while let n = it.next() {
            guard case .atom(let a) = n, a.hasSuffix(":") else { continue }
            if let v = it.next() { result[String(a.dropLast())] = v }
        }
        return result
    }

    // MARK: importing

    /// Entries of a callog, in the order they were added.
    public static func entries(_ text: String, author: String = "", calendar: Calendar = .current) -> [CalendarEntry] {
        var table: [Int: String] = [:]
        var byKey: [String: CalendarEntry] = [:]
        var order: [String] = []
        for node in nodes(text) {
            let items = node.items
            guard case .atom(let op)? = items.first else { continue }
            switch op {
            case "entrytable":
                for row in items.dropFirst() {
                    let r = row.items
                    if r.count >= 2, let n = r[0].text.flatMap({ Int($0) }), let name = r[1].text { table[n] = name }
                }
            case "add":
                guard items.count >= 2, let when = items[1].text else { continue }
                let f = fields(items.dropFirst(2))
                let key = f["key"]?.text ?? UUID().uuidString
                var entry: CalendarEntry?
                if let hashed = f["hashedattributes"] {
                    var attrs: [String: String] = [:]
                    for a in hashed.items {
                        let r = a.items
                        if r.count >= 2, let n = r[0].text.flatMap({ Int($0) }), let name = table[n], let v = r[1].text {
                            attrs[name] = v
                        }
                    }
                    entry = version5(when, key: key, attrs, calendar)
                } else if let list = f["attributes"], f["what"] == nil && f["period"] == nil {
                    // A version 5 record written with full attribute names.
                    var attrs: [String: String] = [:]
                    for a in list.items {
                        let r = a.items
                        if r.count >= 3, let name = r[0].text, let v = r[2].text { attrs[name] = v }
                    }
                    entry = version5(when, key: key, attrs, calendar)
                } else {
                    entry = version4(when, key: key, f, calendar)
                }
                if var e = entry {
                    if e.author.isEmpty { e.author = author }
                    if byKey[key] == nil { order.append(key) }
                    byKey[key] = e
                }
            case "remove":
                let f = fields(items.dropFirst(2))
                if let key = f["key"]?.text, byKey.removeValue(forKey: key) != nil {
                    order.removeAll { $0 == key }
                }
            default:
                continue
            }
        }
        return order.compactMap { byKey[$0] }
    }

    static func uid(_ key: String) -> String { "callog-\(key)" }

    /// ctime(3) text: "Thu Dec 24 09:00:00 2026".
    static func ctime(_ text: String, _ calendar: Calendar) -> Date? {
        let p = text.split(separator: " ")
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        guard p.count >= 5, let m = months.firstIndex(of: String(p[1])), let d = Int(p[2]),
              let y = Int(p[4]) else { return nil }
        let t = p[3].split(separator: ":").compactMap { Int($0) }
        guard t.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: y, month: m + 1, day: d, hour: t[0], minute: t[1], second: t[2]))
    }

    static func monthlyLast(_ start: Date, _ calendar: Calendar) -> Bool {
        calendar.component(.day, from: start) > 28
    }

    // MARK: version 4

    static func version4(_ when: String, key: String, _ f: [String: Node], _ calendar: Calendar) -> CalendarEntry? {
        guard let start = ctime(when, calendar) else { return nil }
        var e = CalendarEntry(uid: uid(key), summary: f["what"]?.text ?? "", start: start)
        e.details = f["details"]?.text ?? ""
        if let d = f["duration"]?.text.flatMap({ Int($0) }), d > 0 { e.end = start.addingTimeInterval(TimeInterval(d)) }
        e.author = f["author"]?.text ?? ""
        let nth = f["nth"]?.text.flatMap { Int($0) } ?? 0
        let ntimes = f["ntimes"]?.text.flatMap { Int($0) } ?? 0
        switch f["period"]?.text ?? "single" {
        case "daily": e.repeats = .daily
        case "weekly": e.repeats = .weekly
        case "biweekly": e.repeats = .biweekly
        case "monthly": e.repeats = .monthlyByDate
        case "yearly": e.repeats = .yearly
        case "nthWeekday": e.repeats = .monthlyByWeekday(last: monthlyLast(start, calendar))
        case "everyNthDay": e.repeats = .everyNthDay(max(1, nth))
        case "everyNthWeek": e.repeats = .everyNthWeek(max(1, nth))
        case "everyNthMonth": e.repeats = .everyNthMonth(max(1, nth))
        case "monThruFri": e.repeats = .monThruFri
        case "monWedFri": e.repeats = .monWedFri
        case "tueThur": e.repeats = .tueThu
        case "daysOfWeek":
            switch nth & 0x7f {
            case 0x3e: e.repeats = .monThruFri
            case 0x2a: e.repeats = .monWedFri
            case 0x14: e.repeats = .tueThu
            default: e.repeats = .weekly
            }
        default: e.repeats = .once
        }
        if e.repeats != .once {
            // convert4-5.c: 999999999 is forever; the every-nth kinds count
            // their times in base periods.
            if ntimes > 0 && ntimes != 999_999_999 {
                switch e.repeats {
                case .everyNthDay(let n), .everyNthWeek(let n), .everyNthMonth(let n):
                    e.count = (ntimes + n - 1) / n
                default: e.count = ntimes
                }
            }
            if let end = f["enddate"]?.text.flatMap({ ctime($0, calendar) }) {
                e.until = end
                e.count = nil
            }
            // Exceptions are 1-based occurrence numbers.
            for o in f["exceptions"]?.items ?? [] {
                if let n = o.text.flatMap({ Int($0) }), n > 0, let d = e.occurrence(n - 1, calendar: calendar) {
                    e.exceptions.append(d)
                }
            }
            e.exceptions.sort()
        }
        for a in f["attributes"]?.items ?? [] {
            let r = a.items.compactMap(\.text)
            guard r.count >= 2 else { continue }
            let lead = Int(r[1]) ?? 0
            switch r[0] {
            case "bp": e.reminders.append(.init(.beep, lead: lead))
            case "fl": e.reminders.append(.init(.flash, lead: lead))
            case "op": e.reminders.append(.init(.popup, lead: lead))
            case "ml": e.reminders.append(.init(.mail, lead: lead, mailTo: r.count > 2 ? r[2] : ""))
            default: break
            }
        }
        for t in f["tags"]?.items ?? [] {
            let r = t.items.compactMap(\.text)
            if r.first == "toDo" { e.kind = .todo }
            if r.count > 1, r[1] == "0" { e.showsTime = false }
        }
        switch f["apptstat"]?.text {
        case "completed": e.status = .completed
        case "cancelled": e.status = .cancelled
        default: e.status = .active
        }
        switch f["privacy"]?.text {
        case "private": e.privacy = .nothing
        case "semiprivate": e.privacy = .timeOnly
        default: e.privacy = .timeAndText
        }
        return e
    }

    // MARK: version 5

    static let entryPrefix = "-//XAPIA/CSA/ENTRYATTR//NONSGML "
    static let privatePrefix = "-//CDE_XAPIA_PRIVATE/CSA/ENTRYATTR//NONSGML "

    static func version5(_ when: String, key: String, _ raw: [String: String], _ calendar: Calendar) -> CalendarEntry? {
        var a: [String: String] = [:]
        for (name, value) in raw {
            var short = name
            for p in [entryPrefix, privatePrefix] where short.hasPrefix(p) { short = String(short.dropFirst(p.count)) }
            if short.hasSuffix("//EN") { short = String(short.dropLast(4)) }
            a[short] = value
        }
        func iso(_ s: String?) -> Date? { s.flatMap { ICalendar.date($0, tzid: nil, calendar: calendar)?.0 } }
        guard let start = iso(a["Start Date"]) ?? iso(when) else { return nil }
        var e = CalendarEntry(uid: uid(key), summary: a["Summary"] ?? "", start: start)
        e.details = a["Description"] ?? ""
        if let end = iso(a["End Date"]), end > start { e.end = end }
        if a["Type"] == "1" { e.kind = .todo }
        if a["Show Time"] == "0" { e.showsTime = false }
        switch a["Classification"] {
        case "1": e.privacy = .nothing
        case "2": e.privacy = .timeOnly
        default: e.privacy = .timeAndText
        }
        switch Int(a["Status"] ?? "") {
        case 6: e.status = .completed
        case 3: e.status = .tentative
        case 0x904: e.status = .cancelled
        default: e.status = .active
        }
        e.author = a["Organizer"] ?? a["Sponsor"] ?? ""
        if let rule = a["Recurrence Rule"] { apply(rule: rule, to: &e, calendar: calendar) }
        for d in (a["Exception Dates"] ?? "").split(separator: " ") {
            if let x = iso(String(d)) { e.exceptions.append(x) }
        }
        e.exceptions.sort()
        let reminders: [(String, CalendarEntry.Reminder.Kind)] = [
            ("Audio Reminder", .beep), ("Flashing Reminder", .flash),
            ("Popup Reminder", .popup), ("Mail Reminder", .mail),
        ]
        for (name, kind) in reminders {
            guard let value = a[name] else { continue }
            let parts = value.split(separator: ":", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
            let lead = abs(ICalendar.seconds(ofDuration: parts.first ?? "") ?? 0)
            // "lead:size:data" or "lead:snooze:count:size:data"
            var data = parts.count == 3 ? parts[2] : parts.count == 5 ? parts[4] : ""
            data = data.replacingOccurrences(of: "\0", with: "")
            e.reminders.append(.init(kind, lead: lead, mailTo: kind == .mail ? data : ""))
        }
        return e
    }

    /// An XAPIA recurrence rule as rpc.cmsd wrote it: "D1 #0", "W2 #5",
    /// "MP1 1- TU #0", "W1 MO WE FR #0 20271231T000000Z", ...
    static func apply(rule: String, to e: inout CalendarEntry, calendar: Calendar) {
        let tokens = rule.split(separator: " ").map(String.init)
        guard let head = tokens.first else { return }
        let letters = head.prefix { $0.isLetter }
        let interval = Int(head.dropFirst(letters.count)) ?? 1
        let days = Set(tokens.filter { ["SU", "MO", "TU", "WE", "TH", "FR", "SA"].contains($0) })
        switch letters {
        case "D":
            if interval == 1 && tokens.contains("#1") { e.repeats = .once; return }
            e.repeats = interval == 1 ? .daily : .everyNthDay(interval)
        case "W":
            if days == ["MO", "TU", "WE", "TH", "FR"] { e.repeats = .monThruFri }
            else if days == ["MO", "WE", "FR"] { e.repeats = .monWedFri }
            else if days == ["TU", "TH"] { e.repeats = .tueThu }
            else { e.repeats = interval == 1 ? .weekly : interval == 2 ? .biweekly : .everyNthWeek(interval) }
        case "MD":
            e.repeats = interval == 1 ? .monthlyByDate : .everyNthMonth(interval)
        case "MP":
            let last = tokens.contains { $0.hasSuffix("-") && Int($0.dropLast()) != nil }
            let fifth = calendar.component(.day, from: e.start) > 28
            e.repeats = .monthlyByWeekday(last: last || fifth)
        case "YM", "YD":
            e.repeats = .yearly
        default:
            return
        }
        if let c = tokens.first(where: { $0.hasPrefix("#") }), let n = Int(c.dropFirst()), n > 0 { e.count = n }
        if let u = tokens.first(where: { $0.count >= 15 && $0.contains("T") && $0.first!.isNumber }),
           let d = ICalendar.date(u, tzid: nil, calendar: calendar)?.0 {
            e.until = d
            e.count = nil
        }
    }
}
