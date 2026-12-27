import CDEGeometry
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
