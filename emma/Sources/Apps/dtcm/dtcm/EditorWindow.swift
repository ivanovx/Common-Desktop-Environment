import EDSGeometry
import DtCmCore
import Foundation
import MotifControls
import MotifGraphics

/// The Appointment and To Do editors (editor.c, todo.c, dssw.c, rfp.c):
/// the entries of the day on top, the fields below, and Insert / Change /
/// Delete / Clear / Close.
final class EditorWindow: FormWindow {
    unowned let app: CalendarApp
    let kind: CalendarEntry.Kind
    private var day = Date()
    private var shown: [CalendarStore.Item] = []
    /// The item the fields came from, for Change and Delete.
    private var current: CalendarStore.Item?
    private var labels: [String] = []

    private let list: FormList
    private let date: FormField, start: FormField, end: FormField
    private let noTime: FormCheckBox, completed: FormCheckBox
    private let what: FormTextArea
    private let repeats: FormOptionMenu, count: FormField, every: FormField, unit: FormOptionMenu
    private let privacy: FormOptionMenu
    private var reminderBoxes: [FormCheckBox] = []
    private var reminderFields: [FormField] = []
    private let mailTo: FormField
    private var change: FormButton!, delete: FormButton!

    static let width = 560

    init(_ app: CalendarApp, kind: CalendarEntry.Kind, owner: FormWindow) {
        self.app = app
        self.kind = kind
        let w = Self.width, left = 90
        list = FormList(PixelRect(x: 14, y: 30, width: w - 28, height: 96), [])
        var y = 138
        date = FormField(PixelRect(x: left, y: y, width: 100, height: 26), "", maximumLength: 10)
        start = FormField(PixelRect(x: left + 160, y: y, width: 86, height: 26), "", maximumLength: 8)
        end = FormField(PixelRect(x: left + 300, y: y, width: 86, height: 26), "", maximumLength: 8)
        noTime = FormCheckBox(PixelRect(x: left + 396, y: y + 3, width: 80, height: 22), "No Time", isOn: false)
        y += 36
        what = FormTextArea(PixelRect(x: left, y: y, width: w - left - 14, height: 64), "", editable: true, wraps: true)
        y += 74
        repeats = FormOptionMenu(PixelRect(x: left, y: y, width: 190, height: 26), Repeat.menu.map(\.0))
        count = FormField(PixelRect(x: left + 240, y: y, width: 60, height: 26), "forever", maximumLength: 8)
        every = FormField(PixelRect(x: left + 352, y: y, width: 34, height: 26), "2", maximumLength: 3)
        unit = FormOptionMenu(PixelRect(x: left + 390, y: y, width: 76, height: 26), ["Days", "Weeks", "Months"])
        y += 36
        privacy = FormOptionMenu(PixelRect(x: left, y: y, width: 230, height: 26), CalendarEntry.Privacy.allCases.map(\.label))
        completed = FormCheckBox(PixelRect(x: left + 250, y: y + 3, width: 120, height: 22), "Completed", isOn: false)
        y += 36
        let kinds = CalendarEntry.Reminder.Kind.allCases
        for (i, k) in kinds.enumerated() {
            let ry = y + i * 30
            reminderBoxes.append(FormCheckBox(PixelRect(x: left, y: ry + 3, width: 80, height: 22), k.rawValue.capitalized, isOn: false))
            reminderFields.append(FormField(PixelRect(x: left + 84, y: ry, width: 50, height: 26), "5", maximumLength: 5))
        }
        mailTo = FormField(PixelRect(x: left + 254, y: y + 90, width: w - left - 268, height: 26), "")
        let height = y + 4 * 30 + 54
        super.init(app.forms, title: kind == .todo ? "Calendar : To Do Editor" : "Calendar : Appointment Editor",
                   width: w, height: height, owner: owner)
        add(FormLabel(PixelRect(x: 14, y: 10, width: 300, height: 18),
                      kind == .todo ? "To Do items of the day:" : "Appointments of the day:", bold: true))
        add(list)
        let labels: [(String, Int, Int)] = [("Date:", 14, 142), ("Start:", left + 110, 142), ("End:", left + 260, 142),
                                            ("What:", 14, 178), ("Repeat:", 14, 252), ("For:", left + 204, 252),
                                            ("Every:", left + 306, 252), ("Privacy:", 14, 288), ("Remind:", 14, 328)]
        for (text, x, ly) in labels { add(FormLabel(PixelRect(x: x, y: ly, width: 76, height: 18), text)) }
        for (i, _) in kinds.enumerated() {
            add(reminderBoxes[i]); add(reminderFields[i])
            add(FormLabel(PixelRect(x: left + 140, y: y + i * 30 + 4, width: 108, height: 18), "minutes before"))
        }
        add(FormLabel(PixelRect(x: left + 254, y: y + 70, width: 200, height: 18), "Mail to:"))
        [date, start, end, noTime, what, repeats, count, every, unit, privacy, completed, mailTo].forEach { add($0) }
        if kind == .todo { end.isEnabled = false } else { completed.isHidden = true }
        let names = ["Insert", "Change", "Delete", "Clear", "Close"]
        let bw = 92, gap = (w - names.count * bw) / (names.count + 1)
        for (i, name) in names.enumerated() {
            let b = add(FormButton(PixelRect(x: gap + i * (bw + gap), y: height - 40, width: bw, height: 25), name) { [unowned self] in
                [insert, changeCurrent, deleteCurrent, clear, close][i]()
            })
            if i == 1 { change = b }
            if i == 2 { delete = b }
        }
        list.onChange = { [unowned self] index in
            guard index >= 0, index < shown.count else { return }
            fill(shown[index])
        }
        repeats.onChange = { [unowned self] _ in updateRepeat() }
        noTime.onChange = { [unowned self] in updateTime() }
        cancelAction = { [unowned self] in close() }
        defaultAction = { [unowned self] in if current == nil { insert() } else { changeCurrent() } }
    }

    func close() {
        hide()
    }

    // MARK: filling

    /// Shows `day`, with `item` in the fields, or empty fields at `at`.
    func load(day d: Date, item: CalendarStore.Item?, at: Date? = nil) {
        day = app.calendar.startOfDay(for: d)
        reloadList()
        if let item { fill(item) } else { clear(at: at) }
        show()
        focus(on: what)
    }

    /// Shows an entry that is not in the calendar yet; Insert adds it.
    func load(draft: CalendarEntry) {
        day = app.calendar.startOfDay(for: draft.start)
        reloadList()
        fill(CalendarStore.Item(entry: draft, start: draft.start))
        current = nil
        updateTime()
        show()
        focus(on: what)
    }

    func reloadList() {
        shown = app.store.items(onDay: day, kind: kind).filter { $0.start >= day }
        labels = shown.map { item in
            let t = item.entry.showsTime ? app.text.time(of: item.start) : "     "
            let mark = kind == .todo ? (item.entry.status == .completed ? "☑ " : "☐ ") : ""
            return mark + t + "  " + item.entry.title
        }
        list.replace(labels, selected: [])
        date.text = app.text.short(day)
    }

    private func fill(_ item: CalendarStore.Item) {
        current = item
        let e = item.entry
        date.text = app.text.short(item.start)
        noTime.isOn = !e.showsTime
        start.text = e.showsTime ? app.text.time(of: item.start) : ""
        end.text = e.showsTime ? item.end.map { app.text.time(of: $0) } ?? "" : ""
        what.text = e.summary
        repeats.selected = e.repeats.menuIndex
        switch e.repeats {
        case .everyNthDay(let n): every.text = "\(n)"; unit.selected = 0
        case .everyNthWeek(let n): every.text = "\(n)"; unit.selected = 1
        case .everyNthMonth(let n): every.text = "\(n)"; unit.selected = 2
        default: break
        }
        count.text = e.count.map { "\($0)" } ?? "forever"
        privacy.selected = CalendarEntry.Privacy.allCases.firstIndex(of: e.privacy) ?? 0
        completed.isOn = e.status == .completed
        for (i, k) in CalendarEntry.Reminder.Kind.allCases.enumerated() {
            let r = e.reminders.first { $0.kind == k }
            reminderBoxes[i].isOn = r != nil
            reminderFields[i].text = "\((r?.lead ?? 300) / 60)"
            if k == .mail { mailTo.text = r?.mailTo ?? "" }
        }
        if let index = shown.firstIndex(where: { $0.entry.uid == item.entry.uid && $0.start == item.start }) {
            list.replace(labels, selected: [index])
        }
        updateRepeat(); updateTime()
    }

    private func clear() { clear(at: nil) }

    private func clear(at: Date?) {
        current = nil
        date.text = app.text.short(at ?? day)
        noTime.isOn = false
        let hour = at ?? app.calendar.date(byAdding: .hour, value: 9, to: day)!
        start.text = app.text.time(of: hour)
        end.text = kind == .todo ? "" : app.text.time(of: hour.addingTimeInterval(3600))
        what.text = ""
        repeats.selected = 0
        count.text = "forever"
        privacy.selected = 0
        completed.isOn = false
        for (i, k) in CalendarEntry.Reminder.Kind.allCases.enumerated() {
            reminderBoxes[i].isOn = k == .popup && kind == .appointment
            reminderFields[i].text = k == .mail ? "120" : "5"
        }
        mailTo.text = CalendarApp.user
        list.replace(labels, selected: [])
        updateRepeat(); updateTime()
    }

    private func updateRepeat() {
        let r = Repeat.menu[repeats.selected].1
        count.isEnabled = r != .once
        let nth = repeats.selected == 10
        every.isEnabled = nth
        unit.isEnabled = nth
        change.isEnabled = current != nil
        delete.isEnabled = current != nil
    }

    private func updateTime() {
        start.isEnabled = !noTime.isOn
        end.isEnabled = !noTime.isOn && kind == .appointment
        change.isEnabled = current != nil
        delete.isEnabled = current != nil
    }

    // MARK: reading the fields

    private func problem(_ text: String) {
        MessageForm(app.forms, owner: self, title: title, text: text)
    }

    /// The entry the fields describe, or nil after telling what is wrong.
    private func entry(base: CalendarEntry?) -> CalendarEntry? {
        guard let d = app.text.day(date.text) else { problem("Invalid Date specified."); return nil }
        let summary = what.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !summary.isEmpty else { problem("Please enter What text."); return nil }
        var e = base ?? CalendarEntry(kind: kind, summary: summary, start: d, author: CalendarApp.user)
        e.summary = summary
        e.showsTime = !noTime.isOn
        e.start = d
        e.end = nil
        if e.showsTime {
            guard let s = app.text.time(start.text) else { problem("Invalid Start time specified."); return nil }
            e.start = app.text.at(d, seconds: s)
            if kind == .appointment, !end.text.trimmingCharacters(in: .whitespaces).isEmpty {
                guard let t = app.text.time(end.text) else { problem("Invalid End time specified."); return nil }
                var stop = app.text.at(d, seconds: t)
                if stop < e.start { stop = app.calendar.date(byAdding: .day, value: 1, to: stop)! }
                e.end = stop
            }
        }
        var r = Repeat.menu[repeats.selected].1
        if repeats.selected == 10 {
            guard let n = Int(every.text), n > 0 else { problem("The Repeat Every value must be an integer with no sign."); return nil }
            r = [Repeat.everyNthDay(n), .everyNthWeek(n), .everyNthMonth(n)][unit.selected]
        }
        if case .monthlyByWeekday = r {
            // A 5th week is always the last; a 4th week asks (askWeek).
            r = .monthlyByWeekday(last: app.calendar.component(.day, from: e.start) > 28)
        }
        e.repeats = r
        e.count = nil
        e.until = nil
        if r != .once {
            let c = count.text.trimmingCharacters(in: .whitespaces).lowercased()
            if c != "forever" && !c.isEmpty {
                guard let n = Int(c), n > 0 else { problem("The For value must be a number or \"forever\"."); return nil }
                e.count = n
            }
        } else {
            e.exceptions = []
        }
        e.privacy = CalendarEntry.Privacy.allCases[privacy.selected]
        if kind == .todo { e.status = completed.isOn ? .completed : .active }
        e.reminders = []
        for (i, k) in CalendarEntry.Reminder.Kind.allCases.enumerated() where reminderBoxes[i].isOn {
            guard let m = Int(reminderFields[i].text), m >= 0 else { problem("The reminder times must be minutes."); return nil }
            e.reminders.append(.init(k, lead: m * 60, mailTo: k == .mail ? mailTo.text : ""))
        }
        return e
    }

    /// rfp.c asks whether a monthly appointment in the 4th week that is
    /// also the last week of its month repeats on the last week.
    private func askWeek(_ e: CalendarEntry, then: @escaping (CalendarEntry) -> Void) {
        guard case .monthlyByWeekday = e.repeats else { return then(e) }
        let c = app.calendar
        let dayOfMonth = c.component(.day, from: e.start)
        let length = c.range(of: .day, in: .month, for: e.start)!.count
        guard dayOfMonth > 21 && dayOfMonth <= 28 && dayOfMonth + 7 > length else { return then(e) }
        MessageForm(app.forms, owner: self, title: "Calendar : Editor - Schedule Appointment",
                    text: "Would you like to schedule this appointment as the last\nweek of the month or the 4th week of the month?",
                    buttons: ["Last Week", "4th Week", "Cancel"]) { answer in
            guard answer < 2 else { return }
            var e = e
            e.repeats = .monthlyByWeekday(last: answer == 0)
            then(e)
        }
    }

    // MARK: buttons

    private func insert() {
        guard var e = entry(base: nil) else { return }
        e.uid = UUID().uuidString
        askWeek(e) { [unowned self] e in
            app.store.put(e)
            saved(focusing: e)
        }
    }

    private func changeCurrent() {
        guard let item = current, let original = app.store.entry(uid: item.entry.uid) else { return clear() }
        guard var e = entry(base: original) else { return }
        guard original.repeats != .once && e.repeats != .once else {
            return askWeek(e) { [unowned self] e in app.store.put(e); saved(focusing: e) }
        }
        MessageForm(app.forms, owner: self, title: "Calendar : Change",
                    text: "This appointment is part of a repeating series.\nChange:",
                    buttons: ["This One Only", "Forward", "All", "Cancel"]) { [unowned self] answer in
            switch answer {
            case 0:
                // The occurrence leaves the series and becomes an entry of its own.
                var series = original
                _ = series.exclude(item.start)
                app.store.put(series)
                e.uid = UUID().uuidString
                e.repeats = .once; e.count = nil; e.exceptions = []
                app.store.put(e)
            case 1:
                var series = original
                if series.end(before: item.start, calendar: app.calendar) { app.store.put(series) } else { app.store.remove(uid: series.uid) }
                e.uid = UUID().uuidString
                e.exceptions = e.exceptions.filter { $0 > item.start }
                if let n = original.count, let k = original.ordinal(of: item.start, calendar: app.calendar) { e.count = e.count ?? max(1, n - k) }
                app.store.put(e)
            case 2:
                // The whole series moves by as much as this occurrence did.
                e.start = original.start.addingTimeInterval(e.start.timeIntervalSince(item.start))
                e.end = e.end.map { original.start.addingTimeInterval($0.timeIntervalSince(item.start)) }
                if e.repeats != original.repeats { e.exceptions = [] }
                app.store.put(e)
            default:
                return
            }
            saved(focusing: e)
        }
    }

    private func deleteCurrent() {
        guard let item = current else { return }
        app.delete(item, owner: self) { [unowned self] in clear(); reloadList() }
    }

    private func saved(focusing e: CalendarEntry) {
        guard app.save(owner: self) else { return }
        day = app.calendar.startOfDay(for: e.start)
        reloadList()
        if let item = shown.first(where: { $0.entry.uid == e.uid }) { fill(item) }
        app.window?.select(CalendarStore.Item(entry: e, start: shown.first(where: { $0.entry.uid == e.uid })?.start ?? e.start))
    }
}
