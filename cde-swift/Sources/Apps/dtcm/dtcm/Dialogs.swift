import DtCmCore
import Foundation
import MotifControls
import MotifGraphics

/// Find (find.c): entries whose text contains a string, within a range of
/// months around the shown day.
final class FindWindow: FormWindow {
    unowned let app: CalendarApp
    private let field = FormField(PixelRect(x: 70, y: 14, width: 300, height: 26), "")
    private let range = FormOptionMenu(PixelRect(x: 70, y: 50, width: 200, height: 26),
                                       ["Within 6 Months", "Within 1 Year", "Within 5 Years"], selected: 1)
    private let list = FormList(PixelRect(x: 14, y: 88, width: 452, height: 200), [])
    private var found: [CalendarStore.Item] = []

    @discardableResult
    init(_ app: CalendarApp, owner: CalendarWindow) {
        self.app = app
        super.init(app.forms, title: "Calendar : Find", width: 480, height: 340, owner: owner)
        app.keep(self)
        add(FormLabel(PixelRect(x: 14, y: 18, width: 56, height: 18), "Find:"))
        add(FormLabel(PixelRect(x: 14, y: 54, width: 56, height: 18), "Search:"))
        [field, range, list].forEach { add($0) }
        add(FormButton(PixelRect(x: 386, y: 14, width: 80, height: 26), "Find") { [unowned self] in search() })
        add(FormButton(PixelRect(x: 106, y: 300, width: 110, height: 25), "Show") { [unowned self] in showSelected() })
        add(FormButton(PixelRect(x: 264, y: 300, width: 110, height: 25), "Close") { [unowned self] in hide() })
        field.onReturn = { [unowned self] in search() }
        list.onActivate = { [unowned self] _ in showSelected() }
        defaultAction = { [unowned self] in search() }
        cancelAction = { [unowned self] in hide() }
        show()
        focus(on: field)
    }

    private func search() {
        let text = field.text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let window = app.window else { return }
        let months = [6, 12, 60][range.selected]
        let c = app.calendar
        let from = c.date(byAdding: .month, value: -months, to: window.day)!
        let to = c.date(byAdding: .month, value: months, to: window.day)!
        found = app.store.find(text, from: from, to: to)
        let lines = found.map { item in
            app.text.short(item.start) + "  " + (item.entry.showsTime ? app.text.time(of: item.start) : "       ") + "  " + item.entry.title
        }
        list.replace(lines.isEmpty ? ["No matches"] : lines, selected: [])
    }

    private func showSelected() {
        guard let i = list.selected.first, i < found.count else { return }
        app.window?.show(.day)
        app.window?.select(found[i])
    }
}

/// Go To Date (goto.c).
final class GoToWindow: FormWindow {
    @discardableResult
    init(_ app: CalendarApp, owner: CalendarWindow) {
        let field = FormField(PixelRect(x: 70, y: 14, width: 130, height: 26), app.text.short(owner.day), maximumLength: 10)
        super.init(app.forms, title: "Calendar : Go To Date", width: 300, height: 100, owner: owner)
        app.keep(self)
        add(FormLabel(PixelRect(x: 14, y: 18, width: 56, height: 18), "Date:"))
        add(field)
        let go: () -> Void = { [unowned self, unowned app, unowned owner] in
            guard let d = app.text.day(field.text) else {
                MessageForm(app.forms, owner: self, title: title, text: "Invalid Date specified.")
                return
            }
            owner.go(to: d)
            hide()
        }
        add(FormButton(PixelRect(x: 40, y: 60, width: 92, height: 25), "Go To", action: go))
        add(FormButton(PixelRect(x: 168, y: 60, width: 92, height: 25), "Cancel") { [unowned self] in hide() })
        field.onReturn = go
        defaultAction = go
        cancelAction = { [unowned self] in hide() }
        show()
        focus(on: field)
    }
}

/// The To Do list (todo.c "To Do List"): the to-do items of the shown month
/// with their state; Done marks them completed.
final class TodoWindow: FormWindow {
    unowned let app: CalendarApp
    private let list = FormList(PixelRect(x: 14, y: 40, width: 452, height: 240), [])
    private let scope = FormOptionMenu(PixelRect(x: 14, y: 8, width: 180, height: 26),
                                       ["This Month", "This Week", "Today", "All"])
    private var items: [CalendarStore.Item] = []

    @discardableResult
    init(_ app: CalendarApp, owner: CalendarWindow) {
        self.app = app
        super.init(app.forms, title: "Calendar : To Do List", width: 480, height: 330, owner: owner)
        add(scope)
        add(list)
        let names = ["Done", "Edit...", "Close"]
        for (i, name) in names.enumerated() {
            add(FormButton(PixelRect(x: 40 + i * 140, y: 292, width: 110, height: 25), name) { [unowned self] in
                [toggle, edit, { [unowned self] in hide() }][i]()
            })
        }
        scope.onChange = { [unowned self] _ in reload() }
        list.onActivate = { [unowned self] _ in toggle() }
        cancelAction = { [unowned self] in hide() }
        app.keep(self)
        app.todoWindows.append(self)
        reload()
        show()
    }

    func reload() {
        guard let window = app.window else { return }
        let c = app.calendar
        var from: Date, to: Date
        switch scope.selected {
        case 0: (from, to) = app.text.span(of: "month", around: window.day)
        case 1: (from, to) = app.text.span(of: "week", around: window.day)
        case 2: (from, to) = app.text.span(of: "day", around: window.day)
        default:
            from = c.date(byAdding: .year, value: -5, to: window.day)!
            to = c.date(byAdding: .year, value: 5, to: window.day)!
        }
        items = app.store.items(from: from, to: to, kind: .todo)
        let lines = items.map { item in
            (item.entry.status == .completed ? "☑ " : "☐ ") + app.text.short(item.start) + "  " + item.entry.title
        }
        let keep = list.selected
        list.replace(lines.isEmpty ? ["No To Do items"] : lines, selected: keep.filter { $0 < lines.count })
    }

    private func toggle() {
        guard let i = list.selected.first, i < items.count, var e = app.store.entry(uid: items[i].entry.uid) else { return }
        if e.repeats != .once {
            // One occurrence of a repeating to-do becomes an item of its own.
            var single = e
            _ = e.exclude(items[i].start)
            app.store.put(e)
            single.uid = UUID().uuidString
            single.repeats = .once; single.count = nil; single.exceptions = []
            single.start = items[i].start
            single.end = nil
            single.status = .completed
            app.store.put(single)
        } else {
            e.status = e.status == .completed ? .active : .completed
            app.store.put(e)
        }
        _ = app.save(owner: self)
    }

    private func edit() {
        guard let i = list.selected.first, i < items.count else { return }
        app.window?.openEditor(.todo, item: items[i])
    }
}
