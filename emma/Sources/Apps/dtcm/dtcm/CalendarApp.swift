import CX11
import DtCmCore
import Foundation
import enum DtSvcCore.ShortCommand
import MotifControls
import MotifDtSvc

final class CalendarApp: DesktopProgram {
    static let user = ToolOptions.user()
    let calendar = Calendar.current
    var text = DateText()
    var store: CalendarStore!
    private(set) var window: CalendarWindow?
    private var editors: [CalendarEntry.Kind: EditorWindow] = [:]
    var todoWindows: [TodoWindow] = []
    /// Dialogs live while they are shown; closed ones go at the next open.
    private var dialogs: [FormWindow] = []

    func keep(_ dialog: FormWindow) {
        dialogs = dialogs.filter(\.isShown) + [dialog]
    }
    /// Reminders up to this time have been given.
    private var remindedUntil = Date()
    private var fileStamp: Date?

    func start(calendarName: String?, view: CalendarView, day: Date, appointment: String?, x: Int?, y: Int?) {
        text.hours24 = resource("hourDisplay").map { $0 == "24" } ?? false
        var options = ToolOptions([])
        options.calendar = calendarName
        var imported = 0
        do {
            let target = calendarName ?? CalendarApp.user
            if target.hasSuffix(".ics") || target.contains("/") {
                store = try options.store()
            } else {
                let user = String(target.split(separator: "@").first ?? Substring(target))
                store = CalendarStore(path: CalendarStore.defaultPath(user: user, home: ToolOptions.home), name: user)
                imported = try store.load(importing: CalendarStore.callogPath(user: user), author: user)
            }
        } catch {
            FileHandle.standardError.write(Data("dtcm: cannot read the calendar: \(error)\n".utf8))
            exit(1)
        }
        fileStamp = stamp()
        let window = CalendarWindow(self, view: view, day: day)
        self.window = window
        if let x, let y { window.place(x: x, y: y) }
        var arguments = Array(CommandLine.arguments.dropFirst()).removingSession()
        // The next session opens the calendar, not the appointment again.
        if let i = arguments.firstIndex(of: "-a") { arguments.removeSubrange(i..<min(i + 2, arguments.count)) }
        setCommand([CommandLine.arguments.first ?? "dtcm"] + arguments, of: window)
        savesSession(of: window, arguments: arguments) { [unowned window] in
            let p = window.position
            return "view: \(window.view.rawValue)\ndate: \(self.text.short(window.day))\nx: \(p.x)\ny: \(p.y)\n"
        }
        window.show()
        if imported > 0 {
            MessageForm(forms, owner: window, title: "Calendar : Import",
                        text: "\(imported) entries were imported from the old calendar\n\(CalendarStore.callogPath(user: store.name))\ninto \(store.path).")
        }
        if let appointment { openAppointment(appointment, in: window) }
        scheduler.schedule("tick", after: 15, repeating: true) { [unowned self] in tick() }
        run()
    }

    /// `-a`: an appointment file in the editor, ready to be inserted.
    private func openAppointment(_ path: String, in window: CalendarWindow) {
        guard let content = CalendarStore.read(path), let entry = try? Insert.entry(ofAppointment: content, text: text) else {
            MessageForm(forms, owner: window, title: "Calendar : Error", text: "\(path)\nholds no appointment.")
            return
        }
        window.go(to: entry.start)
        editor(entry.kind, owner: window).load(draft: entry)
    }

    // MARK: the file

    private func stamp() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: store.path))?[.modificationDate] as? Date
    }

    @discardableResult
    func save(owner: FormWindow) -> Bool {
        do {
            try store.save()
            fileStamp = stamp()
        } catch {
            MessageForm(forms, owner: owner, title: "Calendar : Error", text: "The calendar could not be saved:\n\(error.localizedDescription)")
            return false
        }
        changed()
        return true
    }

    /// Everything that shows entries follows a change.
    func changed() {
        window?.refresh()
        for (_, editor) in editors where editor.isShown { editor.reloadList() }
        todoWindows = todoWindows.filter { $0.isShown }
        todoWindows.forEach { $0.reload() }
    }

    func editor(_ kind: CalendarEntry.Kind, owner: FormWindow) -> EditorWindow {
        if let e = editors[kind] { return e }
        let e = EditorWindow(self, kind: kind, owner: owner)
        editors[kind] = e
        return e
    }

    /// Deletes an entry; a repeating one asks how much (cm_tty_delete).
    func delete(_ item: CalendarStore.Item, owner: FormWindow, then: @escaping () -> Void = {}) {
        let finish: (Int) -> Void = { [unowned self] answer in
            switch answer {
            case 0: store.remove(uid: item.entry.uid, occurrence: item.start)
            case 1: store.remove(uid: item.entry.uid, from: item.start)
            case 2: store.remove(uid: item.entry.uid)
            default: return
            }
            if save(owner: owner) { then() }
        }
        if item.entry.repeats == .once {
            MessageForm(forms, owner: owner, title: "Calendar : Delete",
                        text: "Delete \"\(item.entry.title)\"?", buttons: ["Delete", "Cancel"]) { answer in
                if answer == 0 { finish(2) }
            }
        } else {
            MessageForm(forms, owner: owner, title: "Calendar : Delete",
                        text: "The appointment \"\(item.entry.title)\" is part of a repeating series.\nDelete:",
                        buttons: ["This One Only", "Forward", "All", "Cancel"], answer: finish)
        }
    }

    func importCalendar(_ path: String, owner: FormWindow) {
        guard let entries = CalendarStore.entries(ofFile: path, calendar: calendar), !entries.isEmpty else {
            MessageForm(forms, owner: owner, title: "Calendar : Import", text: "\(path)\nholds no calendar entries.")
            return
        }
        store.merge(entries)
        if save(owner: owner) {
            MessageForm(forms, owner: owner, title: "Calendar : Import", text: "\(entries.count) entries were imported from\n\(path).")
        }
    }

    // MARK: reminders (alarm.c, reminder.c)

    private func tick() {
        // Another program (dtcm_insert, dtcm_delete) changed the file.
        let now = stamp()
        if now != fileStamp, now != nil {
            fileStamp = now
            if (try? store.load()) != nil { changed() }
        }
        remind(until: Date())
    }

    private func remind(until now: Date) {
        let from = remindedUntil
        guard now > from else { return }
        remindedUntil = now
        for entry in store.entries where !entry.reminders.isEmpty && entry.status != .completed && entry.status != .cancelled {
            for r in entry.reminders {
                let lead = TimeInterval(r.lead)
                for start in entry.occurrences(from: from.addingTimeInterval(lead), to: now.addingTimeInterval(lead), calendar: calendar) {
                    fire(r, entry, start)
                }
            }
        }
    }

    private func fire(_ r: CalendarEntry.Reminder, _ entry: CalendarEntry, _ start: Date) {
        let when = entry.showsTime ? text.time(of: start) + " " : ""
        switch r.kind {
        case .beep:
            for _ in 0..<3 { XBell(display, 0) }
            XFlush(display)
        case .flash:
            guard let window else { return }
            for i in 0..<6 {
                scheduler.schedule("flash\(i)", after: 0.25 * Double(i)) { [unowned window] in window.flashing = i % 2 == 0 }
            }
        case .popup:
            MessageForm(forms, owner: nil, title: "Calendar : Reminder",
                        text: text.long(start) + "\n" + when + entry.summary)
        case .mail:
            let to = r.mailTo.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
            guard !to.isEmpty else { return }
            let body = "\(text.long(start))\n\(when)\(entry.summary)\n\n\(entry.details)\n"
            inBackground({ () -> Int32 in
                // Not Foundation's Process: see ShortCommand.
                guard let mail = ShortCommand.find("mail"),
                      let result = ShortCommand.run(mail, ["-s", "Reminder- " + entry.title] + to, input: Data(body.utf8),
                                                    quietOutput: true, quietErrors: true) else { return 127 }
                return result.status ?? 0
            }, then: { _ in })
        }
    }
}
