import CDEGeometry
import DtCmCore
import Foundation
import MotifControls
import MotifGraphics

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
