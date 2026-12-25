import CCairo
import CX11
import DtCmCore
import Foundation
import MotifControls
import MotifGraphics
import MotifTheme

/// The four views of the main window (dayglance.c, weekglance.c,
/// monthglance.c, yearglance.c).
enum CalendarView: String, CaseIterable {
    case day, week, month, year
    var label: String { rawValue.capitalized }
}

/// The main window: menu bar, the row of buttons that moves through time,
/// and the canvas with the current view (calendarA.c).
final class CalendarWindow: FormWindow {
    unowned let app: CalendarApp
    private var menuBar: FormMenuBar!
    private let area = FormCanvas(PixelRect(x: 0, y: 0, width: 10, height: 10))
    private let heading = FormLabel(PixelRect(x: 0, y: 0, width: 10, height: 20), "", size: 14, bold: true)
    private var buttons: [FormButton] = []
    private(set) var view: CalendarView
    private(set) var day: Date
    private(set) var selected: CalendarStore.Item?
    private var hits: [(PixelRect, Hit)] = []
    private var lastClick: (time: Time, x: Int, y: Int)?
    /// Day view: first hour shown (scrolls with the wheel).
    private var firstHour = 7
    var flashing = false { didSet { area.redraw() } }

    enum Hit { case day(Date), item(CalendarStore.Item), hour(Date) }

    var calendar: Calendar { app.calendar }

    init(_ app: CalendarApp, view: CalendarView, day: Date) {
        self.app = app
        self.view = view
        self.day = app.calendar.startOfDay(for: day)
        super.init(app.forms, title: "Calendar : " + app.store.name, width: 720, height: 560, minimumSize: (420, 360))
        menuBar = add(FormMenuBar(width: surface.width, [
            ("File", { [unowned self] in [
                FormMenuItem("Import...", shortcut: "Ctrl+I") { [unowned self] in importFile() },
                .separator,
                FormMenuItem("Exit", shortcut: "Alt+F4") { app.quit() },
            ] }),
            ("Edit", { [unowned self] in [
                FormMenuItem("Appointment...", shortcut: "Ctrl+E") { [unowned self] in openEditor(.appointment) },
                FormMenuItem("To Do...", shortcut: "Ctrl+T") { [unowned self] in openEditor(.todo) },
                .separator,
                FormMenuItem("Delete", shortcut: "Delete", isEnabled: selected != nil) { [unowned self] in deleteSelected() },
            ] }),
            ("View", { [unowned self] in
                CalendarView.allCases.map { v in
                    FormMenuItem(v.label, isChecked: v == self.view) { [unowned self] in show(v) }
                } + [
                    .separator,
                    FormMenuItem("To Do List...") { [unowned self] in TodoWindow(app, owner: self) },
                    FormMenuItem("Find...", shortcut: "Ctrl+F") { [unowned self] in FindWindow(app, owner: self) },
                    FormMenuItem("Go To Date...", shortcut: "Ctrl+G") { [unowned self] in GoToWindow(app, owner: self) },
                ]
            }),
            ("Help", { [unowned self] in [
                FormMenuItem("About Calendar") { [unowned self] in
                    MessageForm(app.forms, owner: self, title: "Calendar : About",
                                text: "Calendar\n\nAppointments and to-do items, kept in\n\(app.store.path)")
                },
            ] }),
        ]))
        let labels = ["◀", "Today", "▶"] + CalendarView.allCases.map(\.label)
        for (i, label) in labels.enumerated() {
            let button = add(FormButton(PixelRect(x: 0, y: 0, width: 10, height: 24), label) { [unowned self] in
                switch i {
                case 0: move(-1)
                case 1: go(to: Date())
                case 2: move(1)
                default: show(CalendarView.allCases[i - 3])
                }
            })
            buttons.append(button)
        }
        add(heading)
        add(area)
        area.onDraw = { [unowned self] context, focused in draw(context, focused: focused) }
        area.onClick = { [unowned self] x, y, time in click(x: x + area.frame.x, y: y + area.frame.y, time: time) }
        area.onKey = { [unowned self] key in self.key(key) }
        area.onWheel = { [unowned self] lines in
            if self.view == .day { firstHour = max(0, min(23, firstHour + lines)); area.redraw() } else { move(lines > 0 ? 1 : -1) }
        }
        area.onMenu = { [unowned self] x, y, time in
            click(x: x + area.frame.x, y: y + area.frame.y, time: 0)
            context.menus.open(itemMenu(), x: position.x + area.frame.x + x, y: position.y + area.frame.y + y, time: time)
        }
        defaultAction = { [unowned self] in openEditor(.appointment) }
        cancelAction = { app.quit() }
        layout()
        refresh()
    }

    override func layout() {
        let width = surface.width, height = surface.height
        menuBar.frame = PixelRect(x: 0, y: 0, width: width, height: FormMenuBar.height)
        var x = 8
        let y = FormMenuBar.height + 6
        for (i, b) in buttons.enumerated() {
            let w = i == 0 || i == 2 ? 32 : i == 1 ? 60 : 58
            b.frame = PixelRect(x: x, y: y, width: w, height: 24)
            x += w + (i == 2 ? 14 : 4)
        }
        heading.frame = PixelRect(x: x + 10, y: y + 3, width: max(10, width - x - 18), height: 20)
        let top = y + 32
        area.frame = PixelRect(x: 6, y: top, width: width - 12, height: height - top - 6)
    }

    // MARK: navigation

    func show(_ v: CalendarView) {
        view = v
        refresh()
    }

    func go(to date: Date, view v: CalendarView? = nil) {
        day = calendar.startOfDay(for: date)
        if let v { view = v }
        selected = nil
        refresh()
    }

    func select(_ item: CalendarStore.Item) {
        day = calendar.startOfDay(for: item.start)
        selected = item
        refresh()
    }

    private func move(_ step: Int) {
        let unit: Calendar.Component = [.day: .day, .week: .weekOfYear, .month: .month, .year: .year][view]!
        day = calendar.date(byAdding: unit, value: step, to: day)!
        selected = nil
        refresh()
    }

    func refresh() {
        if let s = selected, app.store.entry(uid: s.entry.uid) == nil { selected = nil }
        let c = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
        let month = DateText.monthNames[c.month! - 1]
        switch view {
        case .day: heading.text = "\(DateText.dayNames[c.weekday! - 1]), \(month) \(c.day!), \(c.year!)"
        case .week:
            let (from, to) = weekSpan()
            let end = calendar.date(byAdding: .day, value: -1, to: to)!
            heading.text = "Week of \(short(from)) – \(short(end)), \(calendar.component(.year, from: end))"
            _ = from
        case .month: heading.text = "\(month) \(c.year!)"
        case .year: heading.text = "\(c.year!)"
        }
        area.redraw()
    }

    private func short(_ d: Date) -> String {
        let c = calendar.dateComponents([.month, .day], from: d)
        return "\(DateText.monthNames[c.month! - 1].prefix(3)) \(c.day!)"
    }

    private func weekSpan() -> (Date, Date) { app.text.span(of: "week", around: day) }

    private func key(_ key: FormKey) -> Bool {
        let step: Int
        switch key.symbol {
        case .left: step = -1
        case .right: step = 1
        case .up: step = view == .day ? -1 : -7
        case .down: step = view == .day ? 1 : 7
        case .pageUp: move(-1); return true
        case .pageDown: move(1); return true
        case .home: go(to: Date()); return true
        case .space:
            if let s = selected { openEditor(s.entry.kind, item: s) } else { openEditor(.appointment) }
            return true
        case .delete:
            deleteSelected(); return true
        default: return false
        }
        if view == .day, key.symbol == .up || key.symbol == .down {
            let items = app.store.items(onDay: day)
            guard !items.isEmpty else { return true }
            let index = selected.flatMap { s in items.firstIndex { $0.entry.uid == s.entry.uid && $0.start == s.start } }
            let next = index.map { max(0, min(items.count - 1, $0 + step)) } ?? (step > 0 ? 0 : items.count - 1)
            selected = items[next]
            area.redraw()
            return true
        }
        day = calendar.date(byAdding: .day, value: step, to: day)!
        selected = nil
        refresh()
        return true
    }

    private func click(x: Int, y: Int, time: Time) {
        let double = time != 0 && lastClick.map { time &- $0.time < 400 && abs($0.x - x) < 4 && abs($0.y - y) < 4 } ?? false
        lastClick = time == 0 ? nil : (time, x, y)
        guard let hit = hits.last(where: { $0.0.contains(x: x, y: y) })?.1 else { return }
        switch hit {
        case .item(let item):
            select(item)
            if double { openEditor(item.entry.kind, item: item) }
        case .day(let d):
            selected = nil
            if double { go(to: d, view: .day) } else { day = d; refresh() }
        case .hour(let at):
            selected = nil
            day = calendar.startOfDay(for: at)
            refresh()
            if double { openEditor(.appointment, at: at) }
        }
    }

    private func itemMenu() -> [FormMenuItem] {
        var items = [
            FormMenuItem("Appointment...") { [unowned self] in openEditor(.appointment) },
            FormMenuItem("To Do...") { [unowned self] in openEditor(.todo) },
        ]
        if let s = selected {
            items += [.separator,
                      FormMenuItem("Edit \"\(TextLayout.fit(s.entry.title, width: 160, size: 12))\"...") { [unowned self] in
                          openEditor(s.entry.kind, item: s) },
                      FormMenuItem("Delete") { [unowned self] in deleteSelected() }]
        }
        return items
    }

    // MARK: actions

    func openEditor(_ kind: CalendarEntry.Kind, item: CalendarStore.Item? = nil, at: Date? = nil) {
        app.editor(kind, owner: self).load(day: at ?? item?.start ?? day, item: item, at: at)
    }

    private func deleteSelected() {
        guard let s = selected else { return }
        app.delete(s, owner: self)
    }

    private func importFile() {
        _ = FileSelectionForm(app.forms, owner: self, title: "Calendar : Import", filter: "~/*.ics") { [unowned self] path in
            app.importCalendar(path, owner: self)
        }
    }

    // MARK: drawing

    private struct Paint {
        let context: OpaquePointer
        let style = ControlStyle.standard
        func text(_ s: String, x: Int, y: Int, size: Double = 12, bold: Bool = false, color: RGBColor? = nil) {
            CairoDrawing.font(context, style.fontFamily, size: size, bold: bold)
            CairoDrawing.setSource(context, color ?? style.text)
            CairoDrawing.showText(context, s, x: Double(x), y: Double(y))
        }
        func box(_ r: PixelRect, _ color: RGBColor) {
            cairo_set_line_width(context, 1)
            CairoDrawing.setSource(context, color)
            cairo_rectangle(context, Double(r.x) + 0.5, Double(r.y) + 0.5, Double(r.width - 1), Double(r.height - 1))
            cairo_stroke(context)
        }
    }

    private func draw(_ context: OpaquePointer, focused: Bool) {
        let p = Paint(context: context), frame = area.frame
        hits = []
        CairoDrawing.fill(context, frame, flashing ? p.style.text : p.style.fieldFill)
        p.box(frame, p.style.fieldBorder)
        cairo_save(context)
        cairo_rectangle(context, Double(frame.x + 1), Double(frame.y + 1), Double(frame.width - 2), Double(frame.height - 2))
        cairo_clip(context)
        let inner = PixelRect(x: frame.x + 1, y: frame.y + 1, width: frame.width - 2, height: frame.height - 2)
        switch view {
        case .month: drawMonth(p, inner, focused: focused)
        case .week: drawWeek(p, inner, focused: focused)
        case .day: drawDay(p, inner, focused: focused)
        case .year: drawYear(p, inner, focused: focused)
        }
        cairo_restore(context)
    }

    private func isSelected(_ item: CalendarStore.Item) -> Bool {
        selected.map { $0.entry.uid == item.entry.uid && $0.start == item.start } ?? false
    }

    private func label(_ item: CalendarStore.Item, compact: Bool) -> String {
        let mark = item.entry.kind == .todo ? (item.entry.status == .completed ? "☑ " : "☐ ") : ""
        guard item.entry.showsTime, calendar.isDate(item.start, inSameDayAs: item.start) else { return mark + item.entry.title }
        var t = app.text.time(of: item.start)
        if compact { t = t.replacingOccurrences(of: ":00", with: "").replacingOccurrences(of: "m", with: "") }
        return mark + t + " " + item.entry.title
    }

    private func itemLine(_ p: Paint, _ item: CalendarStore.Item, _ rect: PixelRect, compact: Bool, focused: Bool) {
        if isSelected(item) { CairoDrawing.fill(p.context, rect, focused ? p.style.menuSelection : p.style.rowHighlight) }
        let color = item.entry.status == .completed || item.entry.status == .cancelled ? p.style.disabledText : nil
        p.text(TextLayout.fit(label(item, compact: compact), width: rect.width - 4, size: 11), x: rect.x + 2,
               y: rect.y + rect.height - 4, size: 11, color: color)
        hits.append((rect, .item(item)))
    }

    private func drawMonth(_ p: Paint, _ r: PixelRect, focused: Bool) {
        let first = calendar.date(from: calendar.dateComponents([.year, .month], from: day))!
        let lead = calendar.component(.weekday, from: first) - 1
        let gridStart = calendar.date(byAdding: .day, value: -lead, to: first)!
        let header = 20, cw = r.width / 7, ch = (r.height - header) / 6
        CairoDrawing.fill(p.context, PixelRect(x: r.x, y: r.y, width: r.width, height: header), p.style.windowBackground)
        for i in 0..<7 {
            let name = String(DateText.dayNames[i].prefix(3))
            p.text(name, x: r.x + i * cw + cw / 2 - Int(TextLayout.width(name, size: 11, bold: true)) / 2, y: r.y + 15,
                   size: 11, bold: true)
        }
        let month = calendar.component(.month, from: day)
        let items = app.store.items(from: gridStart, to: calendar.date(byAdding: .day, value: 42, to: gridStart)!)
        let today = calendar.startOfDay(for: Date())
        for cell in 0..<42 {
            let d = calendar.date(byAdding: .day, value: cell, to: gridStart)!
            let rect = PixelRect(x: r.x + (cell % 7) * cw, y: r.y + header + (cell / 7) * ch, width: cw, height: ch)
            hits.append((rect, .day(d)))
            if d == day { CairoDrawing.fill(p.context, rect, p.style.rowHighlight) }
            p.box(rect, p.style.fieldBorder)
            let inMonth = calendar.component(.month, from: d) == month
            let number = "\(calendar.component(.day, from: d))"
            if d == today {
                p.box(PixelRect(x: rect.x + 2, y: rect.y + 2, width: rect.width - 4, height: rect.height - 4), p.style.menuSelection)
            }
            p.text(number, x: rect.x + 4, y: rect.y + 14, size: 11, bold: d == today,
                   color: inMonth ? nil : p.style.disabledText)
            let next = calendar.date(byAdding: .day, value: 1, to: d)!
            let mine = items.filter { $0.start < next && ($0.start >= d || ($0.end ?? $0.start) > d) }
            let room = max(0, (rect.height - 20) / 14)
            for (i, item) in mine.prefix(room).enumerated() {
                if i == room - 1 && mine.count > room {
                    p.text("+\(mine.count - room + 1) more", x: rect.x + 4, y: rect.y + 18 + i * 14 + 11, size: 10,
                           color: p.style.disabledText)
                    break
                }
                itemLine(p, item, PixelRect(x: rect.x + 2, y: rect.y + 18 + i * 14, width: rect.width - 4, height: 14),
                         compact: true, focused: focused)
            }
        }
    }

    private func drawWeek(_ p: Paint, _ r: PixelRect, focused: Bool) {
        let (from, _) = weekSpan()
        let header = 22, cw = r.width / 7
        let today = calendar.startOfDay(for: Date())
        CairoDrawing.fill(p.context, PixelRect(x: r.x, y: r.y, width: r.width, height: header), p.style.windowBackground)
        for i in 0..<7 {
            let d = calendar.date(byAdding: .day, value: i, to: from)!
            let col = PixelRect(x: r.x + i * cw, y: r.y, width: cw, height: r.height)
            hits.append((col, .day(d)))
            if d == day { CairoDrawing.fill(p.context, PixelRect(x: col.x, y: col.y + header, width: cw, height: col.height - header), p.style.rowHighlight) }
            p.box(col, p.style.fieldBorder)
            let title = "\(DateText.dayNames[i].prefix(3)) \(calendar.component(.day, from: d))"
            p.text(title, x: col.x + 6, y: col.y + 16, size: 11, bold: true, color: d == today ? p.style.menuSelection : nil)
            for (k, item) in app.store.items(onDay: d).enumerated() {
                let rect = PixelRect(x: col.x + 2, y: col.y + header + 4 + k * 32, width: cw - 4, height: 30)
                if rect.maxY > r.maxY { break }
                if isSelected(item) { CairoDrawing.fill(p.context, rect, focused ? p.style.menuSelection : p.style.rowHighlight) }
                let time = item.entry.showsTime ? app.text.time(of: item.start) : (item.entry.kind == .todo ? "To Do" : "")
                p.text(time, x: rect.x + 2, y: rect.y + 12, size: 10, bold: true)
                p.text(TextLayout.fit(item.entry.title, width: rect.width - 4, size: 11), x: rect.x + 2, y: rect.y + 26, size: 11,
                       color: item.entry.status == .completed ? p.style.disabledText : nil)
                hits.append((rect, .item(item)))
            }
        }
    }

    private func drawDay(_ p: Paint, _ r: PixelRect, focused: Bool) {
        let items = app.store.items(onDay: day)
        let untimed = items.filter { !$0.entry.showsTime || $0.start < day }
        var y = r.y
        let timeWidth = 70
        if !untimed.isEmpty {
            CairoDrawing.fill(p.context, PixelRect(x: r.x, y: y, width: r.width, height: untimed.count * 18 + 6), p.style.windowBackground)
            for (i, item) in untimed.enumerated() {
                itemLine(p, item, PixelRect(x: r.x + timeWidth, y: y + 3 + i * 18, width: r.width - timeWidth - 4, height: 18),
                         compact: false, focused: focused)
            }
            p.text("All Day", x: r.x + 6, y: y + 16, size: 11, bold: true)
            y += untimed.count * 18 + 6
        }
        var hour = firstHour
        while y < r.maxY && hour < 24 {
            let at = calendar.date(byAdding: .hour, value: hour, to: day)!
            let next = calendar.date(byAdding: .hour, value: 1, to: at)!
            let here = items.filter { $0.entry.showsTime && $0.start >= at && $0.start < next }
            let height = max(26, here.count * 18 + 8)
            let row = PixelRect(x: r.x, y: y, width: r.width, height: height)
            hits.append((row, .hour(at)))
            cairo_set_line_width(p.context, 1)
            CairoDrawing.setSource(p.context, p.style.fieldBorder)
            cairo_move_to(p.context, Double(r.x), Double(y) + 0.5)
            cairo_line_to(p.context, Double(r.maxX), Double(y) + 0.5)
            cairo_stroke(p.context)
            p.text(app.text.time(of: at), x: r.x + 6, y: y + 17, size: 11, bold: true)
            for (i, item) in here.enumerated() {
                var text = app.text.time(of: item.start)
                if let end = item.end { text += "–" + app.text.time(of: end) }
                let rect = PixelRect(x: r.x + timeWidth, y: y + 4 + i * 18, width: r.width - timeWidth - 4, height: 18)
                if isSelected(item) { CairoDrawing.fill(p.context, rect, focused ? p.style.menuSelection : p.style.rowHighlight) }
                let line = (item.entry.kind == .todo ? (item.entry.status == .completed ? "☑ " : "☐ ") : "") + text + "  " + item.entry.title
                p.text(TextLayout.fit(line, width: rect.width - 4, size: 12), x: rect.x + 2, y: rect.y + 14,
                       color: item.entry.status == .completed ? p.style.disabledText : nil)
                hits.append((rect, .item(item)))
            }
            y += height
            hour += 1
        }
    }

    private func drawYear(_ p: Paint, _ r: PixelRect, focused: Bool) {
        let year = calendar.component(.year, from: day)
        let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1))!
        let end = calendar.date(byAdding: .year, value: 1, to: start)!
        var busy = Set<Date>()
        for item in app.store.items(from: start, to: end) { busy.insert(calendar.startOfDay(for: item.start)) }
        let cols = 4, rows = 3, mw = r.width / cols, mh = r.height / rows
        let today = calendar.startOfDay(for: Date())
        for m in 0..<12 {
            let box = PixelRect(x: r.x + (m % cols) * mw, y: r.y + (m / cols) * mh, width: mw, height: mh)
            let first = calendar.date(from: DateComponents(year: year, month: m + 1, day: 1))!
            let title = DateText.monthNames[m]
            p.text(title, x: box.x + mw / 2 - Int(TextLayout.width(title, size: 12, bold: true)) / 2, y: box.y + 16, bold: true)
            let cell = min((mw - 12) / 7, (mh - 40) / 7)
            let left = box.x + (mw - cell * 7) / 2
            for i in 0..<7 {
                p.text(String(DateText.dayNames[i].prefix(1)), x: left + i * cell + cell / 2 - 3, y: box.y + 32, size: 10,
                       color: p.style.disabledText)
            }
            let lead = calendar.component(.weekday, from: first) - 1
            let length = calendar.range(of: .day, in: .month, for: first)!.count
            for d in 0..<length {
                let pos = lead + d
                let rect = PixelRect(x: left + (pos % 7) * cell, y: box.y + 36 + (pos / 7) * cell, width: cell, height: cell)
                let date = calendar.date(byAdding: .day, value: d, to: first)!
                if date == day { CairoDrawing.fill(p.context, rect, focused ? p.style.menuSelection : p.style.rowHighlight) }
                if date == today { p.box(rect, p.style.menuSelection) }
                let n = "\(d + 1)"
                p.text(n, x: rect.x + cell / 2 - Int(TextLayout.width(n, size: 10, bold: busy.contains(date))) / 2,
                       y: rect.y + cell - 4, size: 10, bold: busy.contains(date))
                hits.append((rect, .day(date)))
            }
        }
    }
}
