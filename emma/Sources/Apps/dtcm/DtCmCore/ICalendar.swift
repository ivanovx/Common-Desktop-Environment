import Foundation

/// RFC 5545 reading and writing for the entries dtcm knows. The calendar
/// file replaces the callog that rpc.cmsd kept in /var/spool/calendar.
/// Times are written as floating local times, as dtcm showed them; times
/// read with "Z" or a TZID are converted to the local zone.
public enum ICalendar {
    // MARK: writing

    public static func text(_ entries: [CalendarEntry], name: String = "",
                            calendar: Calendar = .current, now: Date = Date()) -> String {
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//EDS//dtcm//EN"]
        if !name.isEmpty { lines.append("X-WR-CALNAME:" + escape(name)) }
        for entry in entries { lines += component(entry, calendar: calendar, now: now) }
        lines.append("END:VCALENDAR")
        return lines.flatMap(fold).joined(separator: "\r\n") + "\r\n"
    }

    static func component(_ e: CalendarEntry, calendar: Calendar, now: Date) -> [String] {
        let tag = e.kind == .todo ? "VTODO" : "VEVENT"
        var l = ["BEGIN:" + tag, "UID:" + e.uid, "DTSTAMP:" + utc(now)]
        let start = e.showsTime ? "DTSTART:" + local(e.start, calendar) : "DTSTART;VALUE=DATE:" + day(e.start, calendar)
        l.append(start)
        if e.kind == .todo {
            l.append((e.showsTime ? "DUE:" + local(e.start, calendar) : "DUE;VALUE=DATE:" + day(e.start, calendar)))
        } else if let end = e.end {
            if e.showsTime { l.append("DTEND:" + local(end, calendar)) } else {
                let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end))!
                l.append("DTEND;VALUE=DATE:" + day(next, calendar))
            }
        }
        l.append("SUMMARY:" + escape(e.summary))
        if !e.details.isEmpty { l.append("DESCRIPTION:" + escape(e.details)) }
        switch e.privacy {
        case .timeAndText: l.append("CLASS:PUBLIC")
        case .timeOnly: l.append("CLASS:CONFIDENTIAL")
        case .nothing: l.append("CLASS:PRIVATE")
        }
        switch (e.kind, e.status) {
        case (.todo, .completed): l.append("STATUS:COMPLETED")
        case (.todo, .cancelled), (.appointment, .cancelled): l.append("STATUS:CANCELLED")
        case (.todo, _): l.append("STATUS:NEEDS-ACTION")
        case (.appointment, .tentative): l.append("STATUS:TENTATIVE")
        case (.appointment, _): l.append("STATUS:CONFIRMED")
        }
        if !e.author.isEmpty { l.append("ORGANIZER;CN=" + param(e.author) + ":mailto:" + e.author) }
        if let rule = rrule(e, calendar) { l.append("RRULE:" + rule) }
        for x in e.exceptions {
            l.append(e.showsTime ? "EXDATE:" + local(x, calendar) : "EXDATE;VALUE=DATE:" + day(x, calendar))
        }
        for r in e.reminders {
            l.append("BEGIN:VALARM")
            switch r.kind {
            case .beep: l.append("ACTION:AUDIO")
            case .flash: l += ["ACTION:DISPLAY", "X-EDS-REMINDER:FLASH"]
            case .popup: l.append("ACTION:DISPLAY")
            case .mail: l.append("ACTION:EMAIL")
            }
            l.append("TRIGGER:" + duration(-r.lead))
            if r.kind != .beep { l.append("DESCRIPTION:" + escape(e.title)) }
            if r.kind == .mail {
                l.append("SUMMARY:" + escape(e.title))
                for to in r.mailTo.split(whereSeparator: { $0 == " " || $0 == "," }) {
                    l.append("ATTENDEE:mailto:" + to)
                }
            }
            l.append("END:VALARM")
        }
        l.append("END:" + tag)
        return l
    }

    static func rrule(_ e: CalendarEntry, _ calendar: Calendar) -> String? {
        var parts: [String]
        let byDay = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"]
        switch e.repeats {
        case .once: return nil
        case .daily: parts = ["FREQ=DAILY"]
        case .weekly: parts = ["FREQ=WEEKLY"]
        case .biweekly: parts = ["FREQ=WEEKLY", "INTERVAL=2"]
        case .monthlyByDate: parts = ["FREQ=MONTHLY"]
        case .monthlyByWeekday(let last):
            let c = calendar.dateComponents([.day, .weekday], from: e.start)
            let n = last ? -1 : (c.day! - 1) / 7 + 1
            parts = ["FREQ=MONTHLY", "BYDAY=\(n)" + byDay[c.weekday! - 1]]
        case .yearly: parts = ["FREQ=YEARLY"]
        case .monThruFri: parts = ["FREQ=WEEKLY", "BYDAY=MO,TU,WE,TH,FR"]
        case .monWedFri: parts = ["FREQ=WEEKLY", "BYDAY=MO,WE,FR"]
        case .tueThu: parts = ["FREQ=WEEKLY", "BYDAY=TU,TH"]
        case .everyNthDay(let n): parts = ["FREQ=DAILY", "INTERVAL=\(n)"]
        case .everyNthWeek(let n): parts = ["FREQ=WEEKLY", "INTERVAL=\(n)"]
        case .everyNthMonth(let n): parts = ["FREQ=MONTHLY", "INTERVAL=\(n)"]
        }
        if let count = e.count { parts.append("COUNT=\(count)") }
        else if let until = e.until {
            let end = calendar.date(bySettingHour: 23, minute: 59, second: 59, of: until) ?? until
            parts.append("UNTIL=" + (e.showsTime ? local(end, calendar) : day(end, calendar)))
        }
        return parts.joined(separator: ";")
    }

    static func local(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d%02d%02dT%02d%02d%02d", c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!)
    }

    static func day(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", c.year!, c.month!, c.day!)
    }

    static func utc(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return local(date, cal) + "Z"
    }

    static func duration(_ seconds: Int) -> String {
        var s = abs(seconds)
        var text = seconds < 0 ? "-P" : "P"
        if s % 86400 == 0 && s > 0 { return text + "\(s / 86400)D" }
        if s >= 86400 { text += "\(s / 86400)D"; s %= 86400 }
        text += "T"
        if s >= 3600 { text += "\(s / 3600)H"; s %= 3600 }
        if s >= 60 { text += "\(s / 60)M"; s %= 60 }
        if s > 0 || text.hasSuffix("T") { text += "\(s)S" }
        return text
    }

    static func escape(_ s: String) -> String {
        var out = ""
        for ch in s {
            switch ch {
            case "\\": out += "\\\\"
            case ";": out += "\\;"
            case ",": out += "\\,"
            case "\n": out += "\\n"
            case "\r": break
            default: out.append(ch)
            }
        }
        return out
    }

    static func param(_ s: String) -> String {
        s.contains(where: { ":;,".contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "") + "\"" : s
    }

    /// Lines longer than 75 octets continue on the next line after a space.
    static func fold(_ line: String) -> [String] {
        var result: [String] = []
        var current = ""
        var size = 0
        for ch in line {
            let n = String(ch).utf8.count
            if size + n > (result.isEmpty ? 75 : 74) {
                result.append(result.isEmpty ? current : " " + current)
                current = ""; size = 0
            }
            current.append(ch); size += n
        }
        result.append(result.isEmpty ? current : " " + current)
        return result
    }

    // MARK: reading

    struct Property {
        var name: String
        var params: [String: String]
        var value: String
    }

    static func unfold(_ text: String) -> [String] {
        var lines: [String] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            if let first = raw.first, first == " " || first == "\t", !lines.isEmpty {
                lines[lines.count - 1] += raw.dropFirst()
            } else if !raw.isEmpty {
                lines.append(String(raw))
            }
        }
        return lines
    }

    static func property(_ line: String) -> Property? {
        var inQuote = false
        var colon: String.Index?
        for i in line.indices {
            if line[i] == "\"" { inQuote.toggle() }
            if line[i] == ":" && !inQuote { colon = i; break }
        }
        guard let colon else { return nil }
        let head = line[..<colon].split(separator: ";").map(String.init)
        guard let name = head.first else { return nil }
        var params: [String: String] = [:]
        for p in head.dropFirst() {
            let kv = p.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 { params[kv[0].uppercased()] = kv[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        }
        return Property(name: name.uppercased(), params: params, value: String(line[line.index(after: colon)...]))
    }

    static func unescape(_ s: String) -> String {
        var out = ""
        var escaped = false
        for ch in s {
            if escaped {
                out.append(ch == "n" || ch == "N" ? "\n" : ch)
                escaped = false
            } else if ch == "\\" { escaped = true } else { out.append(ch) }
        }
        return out
    }

    /// A DATE or DATE-TIME value; `isDate` tells which.
    static func date(_ p: Property, calendar: Calendar) -> (Date, Bool)? {
        date(p.value, tzid: p.params["TZID"], isDate: p.params["VALUE"] == "DATE", calendar: calendar)
    }

    static func date(_ value: String, tzid: String?, isDate: Bool = false, calendar: Calendar) -> (Date, Bool)? {
        let v = value.trimmingCharacters(in: .whitespaces)
        let digits = v.filter(\.isNumber)
        guard digits.count >= 8, let y = Int(digits.prefix(4)),
              let m = Int(digits.dropFirst(4).prefix(2)), let d = Int(digits.dropFirst(6).prefix(2)) else { return nil }
        var cal = calendar
        var c = DateComponents(year: y, month: m, day: d, hour: 0, minute: 0, second: 0)
        let hasTime = !isDate && v.contains("T") && digits.count >= 14
        if hasTime {
            c.hour = Int(digits.dropFirst(8).prefix(2)); c.minute = Int(digits.dropFirst(10).prefix(2))
            c.second = Int(digits.dropFirst(12).prefix(2))
            if v.hasSuffix("Z") { cal.timeZone = TimeZone(identifier: "UTC")! }
            else if let tzid, let zone = TimeZone(identifier: tzid) { cal.timeZone = zone }
        }
        guard let date = cal.date(from: c) else { return nil }
        return (date, !hasTime)
    }

    static func seconds(ofDuration text: String) -> Int? {
        var s = Substring(text.uppercased())
        var sign = 1
        if s.first == "-" { sign = -1; s = s.dropFirst() } else if s.first == "+" { s = s.dropFirst() }
        guard s.first == "P" else { return nil }
        s = s.dropFirst()
        var total = 0, number = 0
        for ch in s {
            if let d = ch.wholeNumberValue { number = number * 10 + d; continue }
            switch ch {
            case "W": total += number * 604800
            case "D": total += number * 86400
            case "H": total += number * 3600
            case "M": total += number * 60
            case "S": total += number
            case "T": break
            default: return nil
            }
            number = 0
        }
        return sign * total
    }

    /// Reads every VEVENT and VTODO. Unknown components and properties are
    /// skipped; a rule dtcm cannot show is read as its nearest kind.
    public static func entries(_ text: String, calendar: Calendar = .current) -> [CalendarEntry] {
        var result: [CalendarEntry] = []
        var props: [Property] = []
        var alarms: [[Property]] = []
        var alarm: [Property]?
        var kind: CalendarEntry.Kind?
        var depth = 0
        for line in unfold(text) {
            guard let p = property(line) else { continue }
            if p.name == "BEGIN" {
                let what = p.value.uppercased()
                if kind == nil && (what == "VEVENT" || what == "VTODO") {
                    kind = what == "VTODO" ? .todo : .appointment
                    props = []; alarms = []; depth = 0
                } else if kind != nil && what == "VALARM" && depth == 0 {
                    alarm = []
                } else if kind != nil { depth += 1 }
                continue
            }
            if p.name == "END", let k = kind {
                let what = p.value.uppercased()
                if what == "VALARM", let a = alarm { alarms.append(a); alarm = nil }
                else if depth > 0 { depth -= 1 }
                else if what == "VEVENT" || what == "VTODO" {
                    if let e = entry(k, props, alarms, calendar) { result.append(e) }
                    kind = nil
                }
                continue
            }
            if kind == nil || depth > 0 { continue }
            if alarm != nil { alarm!.append(p) } else { props.append(p) }
        }
        return result
    }

    static func entry(_ kind: CalendarEntry.Kind, _ props: [Property], _ alarms: [[Property]],
                      _ calendar: Calendar) -> CalendarEntry? {
        func first(_ name: String) -> Property? { props.first { $0.name == name } }
        let startProp = first("DTSTART") ?? first("DUE")
        guard let startProp, let (start, isDate) = date(startProp, calendar: calendar) else { return nil }
        var e = CalendarEntry(uid: first("UID")?.value ?? UUID().uuidString, kind: kind,
                              summary: unescape(first("SUMMARY")?.value ?? ""), start: start)
        e.showsTime = !isDate
        e.details = unescape(first("DESCRIPTION")?.value ?? "")
        if kind == .appointment {
            if let p = first("DTEND"), let (end, endIsDate) = date(p, calendar: calendar) {
                // An all-day DTEND is exclusive: the event ends on the day before.
                e.end = endIsDate ? max(start, end.addingTimeInterval(-86400)) : end
                if endIsDate && e.end == start { e.end = nil }
            } else if let p = first("DURATION"), let s = seconds(ofDuration: p.value), s > 0, !isDate {
                e.end = start.addingTimeInterval(TimeInterval(s))
            }
        }
        switch first("CLASS")?.value.uppercased() {
        case "PRIVATE": e.privacy = .nothing
        case "CONFIDENTIAL": e.privacy = .timeOnly
        default: e.privacy = .timeAndText
        }
        switch first("STATUS")?.value.uppercased() {
        case "COMPLETED": e.status = .completed
        case "CANCELLED": e.status = .cancelled
        case "TENTATIVE": e.status = .tentative
        default: e.status = .active
        }
        if let org = first("ORGANIZER") {
            e.author = org.params["CN"] ?? org.value.replacingOccurrences(of: "mailto:", with: "", options: .caseInsensitive)
        }
        if let rule = first("RRULE") { apply(rule: rule.value, to: &e, calendar: calendar) }
        for p in props where p.name == "EXDATE" {
            for v in p.value.split(separator: ",") {
                guard let (d, dateOnly) = date(String(v), tzid: p.params["TZID"],
                                                isDate: p.params["VALUE"] == "DATE", calendar: calendar) else { continue }
                if dateOnly && e.showsTime {
                    // An EXDATE by day removes the occurrence of that day.
                    let c = calendar.dateComponents([.hour, .minute, .second], from: start)
                    e.exceptions.append(calendar.date(bySettingHour: c.hour!, minute: c.minute!, second: c.second!, of: d) ?? d)
                } else { e.exceptions.append(d) }
            }
        }
        e.exceptions.sort()
        for a in alarms {
            func value(_ n: String) -> String? { a.first { $0.name == n }?.value }
            let action = value("ACTION")?.uppercased() ?? "DISPLAY"
            var reminderKind: CalendarEntry.Reminder.Kind
            switch action {
            case "AUDIO": reminderKind = .beep
            case "EMAIL": reminderKind = .mail
            default: reminderKind = (value("X-EDS-REMINDER") ?? value("X-CDE-REMINDER"))?.uppercased() == "FLASH" ? .flash : .popup
            }
            var lead = 0
            if let trigger = a.first(where: { $0.name == "TRIGGER" }) {
                if trigger.params["VALUE"] == "DATE-TIME", let (at, _) = date(trigger, calendar: calendar) {
                    lead = Int(start.timeIntervalSince(at))
                } else if let s = seconds(ofDuration: trigger.value) {
                    lead = -s
                    if trigger.params["RELATED"] == "END", let end = e.end { lead -= Int(end.timeIntervalSince(start)) }
                }
            }
            let to = a.filter { $0.name == "ATTENDEE" }
                .map { $0.value.replacingOccurrences(of: "mailto:", with: "", options: .caseInsensitive) }
            if e.reminders.contains(where: { $0.kind == reminderKind }) { continue }
            e.reminders.append(.init(reminderKind, lead: max(0, lead), mailTo: to.joined(separator: " ")))
        }
        return e
    }

    static func apply(rule text: String, to e: inout CalendarEntry, calendar: Calendar) {
        var fields: [String: String] = [:]
        for part in text.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1).map { String($0).uppercased() }
            if kv.count == 2 { fields[kv[0]] = kv[1] }
        }
        let interval = Int(fields["INTERVAL"] ?? "1") ?? 1
        let byDay = fields["BYDAY"].map { $0.split(separator: ",").map(String.init) } ?? []
        switch fields["FREQ"] {
        case "DAILY":
            e.repeats = interval == 1 ? .daily : .everyNthDay(interval)
        case "WEEKLY":
            let days = Set(byDay.map { String($0.suffix(2)) })
            if days == ["MO", "TU", "WE", "TH", "FR"] { e.repeats = .monThruFri }
            else if days == ["MO", "WE", "FR"] { e.repeats = .monWedFri }
            else if days == ["TU", "TH"] { e.repeats = .tueThu }
            else { e.repeats = interval == 1 ? .weekly : interval == 2 ? .biweekly : .everyNthWeek(interval) }
        case "MONTHLY":
            if let d = byDay.first, d.count > 2 || fields["BYSETPOS"] != nil {
                let n = Int(d.dropLast(2)) ?? Int(fields["BYSETPOS"] ?? "") ?? 1
                e.repeats = .monthlyByWeekday(last: n < 0)
            } else {
                e.repeats = interval == 1 ? .monthlyByDate : .everyNthMonth(interval)
            }
        case "YEARLY":
            e.repeats = .yearly
        case "HOURLY", "MINUTELY", "SECONDLY":
            e.repeats = .daily
        default:
            return
        }
        if let c = fields["COUNT"], let n = Int(c) { e.count = n }
        else if let u = fields["UNTIL"], let (d, _) = date(u, tzid: nil, calendar: calendar) { e.until = d }
    }
}
