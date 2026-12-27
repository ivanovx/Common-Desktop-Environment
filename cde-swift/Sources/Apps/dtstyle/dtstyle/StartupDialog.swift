import CDEGeometry
import DtStyleCore
import DtSvcCore
import MotifControls
import MotifGraphics

/// Startup.c
final class StartupDialog: StyleDialog {
    private let start = FormRadioGroup(x: margin + 10, y: 34, width: 300, ["Resume current session", "Return to Home session"], selected: 0)
    private let confirm = FormRadioGroup(x: margin + 10, y: 110, width: 200, ["On", "Off"], selected: 0, vertical: false)
    private var home: FormButton!
    private var old: SessionStateInfo?

    init(_ app: StyleApp) {
        super.init(app, .startup, width: 370, height: 190)
        add(FormGroup(PixelRect(x: margin, y: 12, width: 342, height: 72), "At Login:"))
        add(FormGroup(PixelRect(x: margin, y: 90, width: 342, height: 50), "Logout Confirmation Dialog:"))
        add(start)
        add(confirm)
        home = add(FormButton(PixelRect(x: margin, y: 152, width: 170, height: 25), "Set Home Session ...") { [unowned self] in askForHome() })
    }

    override func load() {
        old = app.session.state
        for control in [start, confirm, home] as [FormControl] { control.isEnabled = old != nil }
        guard let old else {
            app.mailbox.post { [weak self] in
                self?.inform("The Session Manager is not running.\nStartup settings are not valid.", title: "Warning")
            }
            return
        }
        start.selected = old.startState == StartupMode.returnHome ? 1 : 0
        confirm.selected = old.confirmMode == StartupMode.quiet ? 1 : 0
    }

    private var startState: Int { start.selected == 1 ? StartupMode.returnHome : StartupMode.resumeCurrent }
    private var confirmMode: Int { confirm.selected == 1 ? StartupMode.quiet : StartupMode.verbose }

    private func askForHome() {
        MessageForm(app.forms, owner: self, title: "Warning", text: "This will replace your home session with\nthe current session.\n\nContinue?",
                    buttons: ["OK", "Cancel"]) { [self] answer in
            if answer == 0 { app.session.saveToHome(startState: startState, confirmMode: confirmMode) }
        }
    }

    override func apply() -> Bool {
        guard old != nil else { return true }
        app.session.change([.start, .confirm]) {
            $0.startState = startState
            $0.confirmMode = confirmMode
        }
        return true
    }
}
