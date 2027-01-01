import CCairo
import EDSGeometry
import DtPrintCore
import Foundation
import MotifControls
import MotifGraphics
import MotifTheme

/// The window of the printers and their jobs (DtMainW.C, DtWorkArea.C).
final class PrintWindow: FormWindow {
    private unowned let app: PrintApp
    private var menuBar: FormMenuBar!
    private let area = FormCanvas(PixelRect(x: 0, y: 0, width: 10, height: 10))
    private let status = FormLabel(PixelRect(x: 0, y: 0, width: 10, height: 18), "")
    private(set) var view: PrintView
    private var rows: [PrintRow] = []
    private var selected: Int?
    private var top = 0

    init(_ app: PrintApp, view: PrintView, title: String) {
        self.app = app
        self.view = view
        super.init(app.forms, title: title, width: view.showsAll ? 660 : 560, height: 420, minimumSize: (320, 220))
        menuBar = add(FormMenuBar(width: surface.width, [
            (view.showsAll ? "Printers" : "Printer", { [unowned self] in [
                FormMenuItem("Find...", shortcut: "Ctrl+F") { [unowned self] in FindWindow(app, owner: self) },
                .separator,
                FormMenuItem("Exit", shortcut: "Alt+F4") { app.quit() },
            ] }),
            ("Selected", { [unowned self] in selectedMenu() }),
            ("View", { [unowned self] in viewMenu() }),
            ("Help", { [unowned self] in [
                FormMenuItem("About Print Manager") { [unowned self] in
                    MessageForm(app.forms, owner: self, title: self.title,
                                text: "Print Manager\n\nShows the printers of the system and the jobs that wait in them.")
                },
            ] }),
        ]))
        add(area)
        add(status)
        area.onDraw = { [unowned self] context, focused in draw(context, focused: focused) }
        area.onClick = { [unowned self] x, y, _ in click(x: x, y: y) }
        area.onKey = { [unowned self] key in self.key(key) }
        area.onWheel = { [unowned self] lines in scroll(lines * rowHeight) }
        area.onMenu = { [unowned self] x, y, time in
            click(x: x, y: y)
            context.menus.open(selectedMenu(), x: position.x + area.frame.x + x, y: position.y + area.frame.y + y, time: time)
        }
        cancelAction = { app.quit() }
        layout()
        update(view)
    }

    override func layout() {
        let width = surface.width, height = surface.height
        menuBar.frame = PixelRect(x: 0, y: 0, width: width, height: FormMenuBar.height)
        let bottom = view.settings.showsStatusLine ? 26 : 0
        area.frame = PixelRect(x: 6, y: FormMenuBar.height + 6, width: width - 12, height: height - FormMenuBar.height - 12 - bottom)
        status.frame = PixelRect(x: 10, y: height - 22, width: width - 20, height: 18)
        status.isHidden = !view.settings.showsStatusLine
    }

    /// New printers, jobs or settings.
    func update(_ view: PrintView) {
        let old = selected.flatMap { rows.indices.contains($0) ? rows[$0] : nil }
        let settingsChanged = view.settings != self.view.settings
        self.view = view
        rows = view.rows
        // The selection stays on the same printer or job.
        selected = old.flatMap { old in rows.firstIndex { Self.same($0, old) } }
        status.text = view.statusLine
        if settingsChanged { layout() }
        scroll(0)
        area.redraw()
    }

    private static func same(_ a: PrintRow, _ b: PrintRow) -> Bool {
        switch (a, b) {
        case (.printer(let x, _), .printer(let y, _)): x.name == y.name
        case (.job(let x), .job(let y)): x.printer == y.printer && x.number == y.number
        case (.empty(let x), .empty(let y)): x == y
        default: false
        }
    }

    // MARK: drawing

    private var iconSize: Int {
        switch view.settings.representation {
        case .largeIcon: 32
        case .smallIcon, .details: 16
        case .nameOnly: 0
        }
    }

    private var rowHeight: Int { max(iconSize + 8, 22) }

    private func draw(_ context: OpaquePointer, focused: Bool) {
        let style = ControlStyle.standard, frame = area.frame
        CairoDrawing.fill(context, frame, style.fieldFill)
        cairo_set_line_width(context, 1)
        CairoDrawing.setSource(context, style.fieldBorder)
        cairo_rectangle(context, Double(frame.x) + 0.5, Double(frame.y) + 0.5, Double(frame.width - 1), Double(frame.height - 1))
        cairo_stroke(context)
        let height = rowHeight
        if view.settings.representation == .details {
            CairoDrawing.fill(context, PixelRect(x: frame.x + 1, y: frame.y + 1, width: frame.width - 2, height: 20), style.windowBackground)
            CairoDrawing.font(context, style.fontFamily, size: 11, bold: true)
            CairoDrawing.setSource(context, style.text)
            for (title, x) in zip(["Name", "Position", "Owner", "Number", "Size", "Date", "Time"], detailColumns) {
                CairoDrawing.showText(context, title, x: Double(frame.x + x), y: Double(frame.y + 15))
            }
        }
        let origin = frame.y + headerHeight
        for (index, row) in rows.enumerated() {
            let y = origin + index * height - top
            guard y + height > origin, y < frame.maxY else { continue }
            let rect = PixelRect(x: frame.x + 2, y: y, width: frame.width - 4, height: height)
            if index == selected {
                CairoDrawing.fill(context, rect, focused ? style.menuSelection : style.rowHighlight)
            }
            let textColor = index == selected && focused ? style.menuSelectedText : style.listText
            cairo_save(context)
            cairo_rectangle(context, Double(frame.x + 1), Double(origin), Double(frame.width - 2), Double(frame.maxY - origin - 1))
            cairo_clip(context)
            drawRow(context, row, rect: rect, color: textColor)
            cairo_restore(context)
        }
        if rows.isEmpty {
            CairoDrawing.font(context, style.fontFamily, size: 12)
            CairoDrawing.setSource(context, style.disabledText)
            CairoDrawing.showText(context, app.isLoading ? "Getting the printers..." : "No printers", x: Double(frame.x + 12), y: Double(origin + 20))
        }
    }

    private var headerHeight: Int { view.settings.representation == .details ? 22 : 2 }
    private let detailColumns = [36, 230, 290, 370, 430, 500, 560]

    private func drawRow(_ context: OpaquePointer, _ row: PrintRow, rect: PixelRect, color: RGBColor) {
        let style = ControlStyle.standard, size = iconSize, baseline = Double(rect.y + rect.height / 2 + 5)
        func icon(_ key: String, x: Int) {
            guard size > 0, let surface = app.icon(key, size: size, loaded: { [weak self] in self?.area.redraw() }) else { return }
            cairo_set_source_surface(context, surface, Double(x), Double(rect.y + (rect.height - size) / 2))
            cairo_paint(context)
        }
        func text(_ string: String, x: Int, bold: Bool = false, color: RGBColor = color) {
            CairoDrawing.font(context, style.fontFamily, size: 12, bold: bold)
            CairoDrawing.setSource(context, color)
            CairoDrawing.showText(context, string, x: Double(x), y: baseline)
        }
        let gap = size > 0 ? size + 8 : 0
        switch row {
        case .printer(let printer, let isOpen):
            var x = rect.x + 6
            if view.showsAll {
                // The open/close box (Dtplus, Dtminus).
                let box = PixelRect(x: x, y: rect.y + (rect.height - 11) / 2, width: 11, height: 11)
                CairoDrawing.setSource(context, color)
                cairo_rectangle(context, Double(box.x) + 0.5, Double(box.y) + 0.5, 10, 10)
                cairo_move_to(context, Double(box.x) + 3, Double(box.y) + 5.5)
                cairo_line_to(context, Double(box.x) + 8, Double(box.y) + 5.5)
                if !isOpen {
                    cairo_move_to(context, Double(box.x) + 5.5, Double(box.y) + 3)
                    cairo_line_to(context, Double(box.x) + 5.5, Double(box.y) + 8)
                }
                cairo_stroke(context)
                x += 18
            }
            icon(app.printerIcon(printer.name), x: x)
            x += gap
            let label = app.printerLabel(printer.name)
            text(label, x: x, bold: true)
            x += Int(TextLayout.width(label, size: 12, bold: true)) + 10
            if view.settings.showsProblemFlag, printer.hasProblem {
                text("\u{26A0}", x: x, color: RGBColor(hex: 0xC62828))
                x += 20
            }
            if view.settings.showsLabels, view.settings.representation != .nameOnly {
                text(printer.deviceText, x: x, color: style.disabledText)
            }
        case .job(let job):
            let x = rect.x + (view.showsAll ? 42 : 14)
            icon("DtPrtjb|document-print|Dtdata", x: x)
            if view.settings.representation == .details {
                text(TextLayout.fit(job.name, width: detailColumns[1] - (x - rect.x) - gap - 6, size: 12), x: x + gap)
                for (value, column) in zip(["\(job.position)", job.owner, job.number, job.size, job.date, job.time], detailColumns.dropFirst()) {
                    text(value, x: rect.x - 2 + column)
                }
            } else {
                text(job.name, x: x + gap)
                if view.settings.showsLabels {
                    let width = Int(TextLayout.width(job.name, size: 12))
                    text("\(job.owner)  #\(job.number)  \(job.size) bytes", x: x + gap + width + 12, color: style.disabledText)
                }
            }
        case .empty:
            text("(no jobs)", x: rect.x + (view.showsAll ? 42 : 14), color: style.disabledText)
        }
    }

    // MARK: input

    private func click(x: Int, y: Int) {
        let index = (y - headerHeight + top) / rowHeight
        guard y >= headerHeight, rows.indices.contains(index) else { return }
        let again = selected == index
        selected = index
        focus(on: area)
        area.redraw()
        // The box, or a second click, opens and closes a printer.
        if case .printer(let printer, _) = rows[index], view.showsAll, x < 30 || again {
            toggle(printer.name)
        } else if again, case .job(let job) = rows[index] {
            JobWindow(app.forms, owner: self, job: job)
        }
    }

    private func key(_ key: FormKey) -> Bool {
        switch key.symbol {
        case .up: move(-1)
        case .down: move(1)
        case .delete: cancelSelected()
        case .space:
            switch selected.map({ rows[$0] }) {
            case .printer(let printer, _)?: if view.showsAll { toggle(printer.name) }
            case .job(let job)?: JobWindow(app.forms, owner: self, job: job)
            default: return false
            }
        default: return false
        }
        return true
    }

    private func move(_ step: Int) {
        guard !rows.isEmpty else { return }
        selected = min(max((selected ?? -1) + step, 0), rows.count - 1)
        if let selected {
            let y = selected * rowHeight, visible = area.frame.height - headerHeight - 4
            if y < top { top = y } else if y + rowHeight > top + visible { top = y + rowHeight - visible }
        }
        area.redraw()
    }

    private func scroll(_ delta: Int) {
        let total = rows.count * rowHeight, visible = area.frame.height - headerHeight - 4
        top = min(max(top + delta, 0), max(0, total - visible))
        area.redraw()
    }

    private func toggle(_ name: String) {
        var settings = view.settings
        if settings.open.contains(name) { settings.open.remove(name) } else { settings.open.insert(name) }
        app.change(settings)
    }

    // MARK: menus

    private var selectedRow: PrintRow? { selected.flatMap { rows.indices.contains($0) ? rows[$0] : nil } }

    /// The Selected menu: what can be done with the printer or the job (DtActions.C).
    private func selectedMenu() -> [FormMenuItem] {
        switch selectedRow {
        case .printer(let printer, let isOpen)?:
            var items: [FormMenuItem] = []
            if view.showsAll {
                items.append(isOpen ? FormMenuItem("Close") { [unowned self] in toggle(printer.name) }
                                    : FormMenuItem("Open") { [unowned self] in toggle(printer.name) })
                items.append(FormMenuItem("Hide") { [unowned self] in
                    var settings = view.settings
                    settings.hidden.insert(printer.name)
                    app.change(settings)
                })
            }
            items.append(FormMenuItem("Properties...", shortcut: "Ctrl+Backspace") { [unowned self] in
                PrinterWindow(app, owner: self, printer: printer)
            })
            return items
        case .job(let job)?:
            return [
                FormMenuItem("Cancel", shortcut: "Delete") { [unowned self] in cancelSelected() },
                FormMenuItem("Properties...", shortcut: "Ctrl+Backspace") { [unowned self] in JobWindow(app.forms, owner: self, job: job) },
            ]
        default:
            return [FormMenuItem("Properties...", isEnabled: false) {}]
        }
    }

    private func viewMenu() -> [FormMenuItem] {
        var items = [FormMenuItem("Set Options...") { [unowned self] in OptionsWindow(app, owner: self) }]
        if view.showsAll {
            items.append(FormMenuItem("Show Hidden Printers", isEnabled: !view.settings.hidden.isEmpty) { [unowned self] in
                var settings = view.settings
                settings.hidden = []
                app.change(settings)
            })
        }
        return items
    }

    /// "Cancel": asks, then `cancel printer-number`.
    func cancelSelected() {
        guard case .job(let job)? = selectedRow else { return }
        cancel([job])
    }

    func cancel(_ jobs: [PrintJob]) {
        guard let first = jobs.first else { return }
        let what = jobs.count == 1 ? first.name : "\(jobs.count) print jobs"
        MessageForm(app.forms, owner: self, title: "\(title) - Cancel \(what)", text: "Are you sure you want to cancel \(what)?",
                    buttons: ["Yes", "No"]) { [unowned self] answer in
            guard answer == 0 else { return }
            app.cancel(jobs, owner: self)
        }
    }

    /// Selects a job that Find found.
    func show(_ job: PrintJob) {
        if view.showsAll, !view.isOpen(job.printer) {
            var settings = view.settings
            settings.open.insert(job.printer)
            settings.hidden.remove(job.printer)
            app.change(settings)
        }
        if let index = rows.firstIndex(where: { if case .job(let other) = $0 { other.number == job.number && other.printer == job.printer } else { false } }) {
            selected = index
            move(0)
        }
    }
}
