import CDEGeometry
import CX11
import DtTaskCore
import Foundation
import MotifControls
import MotifGraphics
import MotifX11

final class TaskWindow: FormWindow {
    private static let margin = 14

    unowned let app: TaskApp
    private let meters = UsageMeters(.zero)
    private let scopes = FormRadioGroup(x: 0, y: 0, width: 420, ["My processes", "Root processes"], selected: 0, vertical: false)
    let table = ProcessTable(.zero)
    private let status = FormLabel(.zero, "")
    private var endButton: FormButton!, forceButton: FormButton!
    /// All processes of the last sample.
    private var processes: [ProcessEntry] = []

    private var scope: ProcessScope { ProcessScope(rawValue: scopes.selected) ?? .mine }

    init(_ app: TaskApp) {
        self.app = app
        super.init(app.forms, title: "Task Manager", width: 820, height: 560, minimumSize: (640, 360))
        add(meters)
        add(scopes)
        add(table)
        add(status)
        endButton = add(FormButton(.zero, "End") { [unowned self] in end(.end) })
        forceButton = add(FormButton(.zero, "Force End") { [unowned self] in end(.force) })
        scopes.onChange = { [unowned self] in
            table.replace(shown)
            showCount()
        }
        table.onSelect = { [unowned self] in updateButtons() }
        table.onDelete = { [unowned self] in end(.end) }
        table.onMenu = { [unowned self] in openMenu(x: $0, y: $1, time: $2) }
        cancelAction = { [unowned app] in app.quit() }
        layout()
        updateButtons()
        focus(on: table)
        startSampling()
    }

    override func layout() {
        let margin = Self.margin, width = surface.width - 2 * margin, bottom = surface.height - margin - 26
        meters.frame = PixelRect(x: margin, y: margin, width: width, height: UsageMeters.height)
        let listTop = margin + UsageMeters.height + 8
        scopes.frame = PixelRect(x: margin, y: listTop, width: min(width, 420), height: 22)
        table.frame = PixelRect(x: margin, y: listTop + 28, width: width, height: bottom - 10 - listTop - 28)
        forceButton.frame = PixelRect(x: margin + width - 110, y: bottom, width: 110, height: 26)
        endButton.frame = PixelRect(x: margin + width - 230, y: bottom, width: 110, height: 26)
        status.frame = PixelRect(x: margin, y: bottom + 5, width: width - 245, height: 17)
    }

    /// Another program asked for the Task Manager.
    func present() {
        show()
        XMapRaised(app.display, window)
        XSetInputFocus(app.display, window, RevertToParent, 0)
        XFlush(app.display)
    }

    // MARK: samples

    /// Nothing is measured while nobody can see it.
    override func unhandled(_ event: inout XEvent) -> Bool {
        switch event.type {
        case XEventKind.unmapNotify: app.scheduler.cancel("sample")
        case XEventKind.mapNotify: if !app.scheduler.isScheduled("sample") { startSampling() }
        default: return false
        }
        return true
    }

    private func startSampling() {
        // The first one has no percents: they need a second one.
        refresh()
        app.scheduler.schedule("first", after: 0.5) { [weak self] in self?.refresh() }
        app.scheduler.schedule("sample", after: TaskApp.interval, repeating: true) { [weak self] in self?.refresh() }
    }

    private func refresh() {
        app.sample { [weak self] sample in
            guard let self else { return }
            processes = sample.processes
            meters.usage = sample.usage
            table.update(shown)
            showCount()
        }
    }

    private var shown: [ProcessEntry] {
        let user = UInt32(geteuid()), scope = scope
        return processes.filter { scope.contains($0, user: user) }
    }

    private func showCount() { status.text = "\(table.entries.count) of \(processes.count) processes" }

    // MARK: ending a process

    private func updateButtons() {
        let canEnd = table.selection?.canEnd == true
        endButton.isEnabled = canEnd
        forceButton.isEnabled = canEnd
    }

    private func openMenu(x: Int, y: Int, time: Time) {
        guard let entry = table.selection else { return }
        let dots = entry.needsPassword ? " (password)…" : "…"
        context.menus.open([
            FormMenuItem("End" + dots, isEnabled: entry.canEnd) { [weak self] in self?.end(.end) },
            FormMenuItem("Force End" + dots, isEnabled: entry.canEnd) { [weak self] in self?.end(.force) },
        ], x: x, y: y, time: time)
    }

    private func end(_ request: EndRequest) {
        guard let entry = table.selection, entry.canEnd else { return }
        if entry.needsPassword, geteuid() != 0 { return endAsRoot(entry, request) }
        MessageForm(context, owner: self, title: "Task Manager", text: Self.question(entry, request),
                    buttons: [Self.verb(request), "Cancel"]) { [weak self] answer in
            guard answer == 0 else { return }
            self?.show(ProcessEnder.end(entry, request), entry, request)
        }
    }

    private func endAsRoot(_ entry: ProcessEntry, _ request: EndRequest) {
        app.background({ ProcessEnder.rootMethod() }, then: { [weak self] method in
            guard let self else { return }
            switch method {
            case .sudo(let sudo): askPassword(entry, request, sudo: sudo)
            case .terminal(let su): endInTerminal(entry, request, su: su)
            case .direct: show(ProcessEnder.end(entry, request), entry, request)
            case .none: message("Neither sudo nor su is installed, so a process of root cannot be ended here.")
            }
        })
    }

    private func askPassword(_ entry: ProcessEntry, _ request: EndRequest, sudo: String, note: String = "") {
        PasswordForm(context, owner: self, text: note + Self.question(entry, request) + " It belongs to root: type your password to confirm.",
                     button: Self.verb(request)) { [weak self] password in
            guard let self, let password else { return }
            status.text = "Checking the password…"
            app.background({ ProcessEnder.end(entry, request, sudo: sudo, password: password) }, then: { [weak self] result in
                guard let self else { return }
                switch result {
                case .wrongPassword: askPassword(entry, request, sudo: sudo, note: "The password is not correct. ")
                case .notAllowed:
                    if let su = ProcessEnder.su { endInTerminal(entry, request, su: su) } else { show(result, entry, request) }
                default: show(result, entry, request)
                }
            })
        }
    }

    /// su takes the password of root only in a terminal.
    private func endInTerminal(_ entry: ProcessEntry, _ request: EndRequest, su: String) {
        if let error = app.openTerminal(ProcessEnder.terminalCommand(entry, request, su: su)) {
            message("Cannot open a terminal for the password: \(error)")
        }
    }

    private func show(_ result: EndResult, _ entry: ProcessEntry, _ request: EndRequest) {
        switch result {
        case .sent, .gone: app.scheduler.schedule("ended", after: 0.3) { [weak self] in self?.refresh() }
        case .wrongPassword: message("The password is not correct.")
        case .notAllowed: message("You are not allowed to end processes of root.")
        case .failed(let reason): message("Cannot end \(entry.name) (\(entry.pid)): \(reason)")
        }
    }

    private func message(_ text: String) { MessageForm(context, owner: self, title: "Task Manager", text: text) }

    private static func verb(_ request: EndRequest) -> String { request == .end ? "End" : "Force End" }

    private static func question(_ entry: ProcessEntry, _ request: EndRequest) -> String {
        "\(verb(request)) \(entry.name) (\(entry.pid))?" + (request == .force ? " Its unsaved work will be lost." : "")
    }
}
