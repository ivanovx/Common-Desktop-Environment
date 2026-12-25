// Fonts, windows and the start of the session.

import CCairo
import DtStyleCore
import DtSvcCore
import MotifControls
import MotifDtSvc
import MotifGraphics

/// Font.c
final class FontDialog: StyleDialog {
    private static let sample = "AaBbCcDdEeFfGg0123456789"
    private var choices = FontChoice.standard
    private var old: Int?
    private var hasWarned = false
    private let sizes = FormList(PixelRect(x: margin, y: 34, width: 76, height: 148), [])
    private let preview = FormCanvas(PixelRect(x: 104, y: 34, width: 402, height: 130))

    init(_ app: StyleApp) {
        super.init(app, .font, width: 520, height: 180)
        add(FormLabel(PixelRect(x: margin, y: 12, width: 76, height: 17), "Size", bold: true))
        add(FormLabel(PixelRect(x: 104, y: 12, width: 200, height: 17), "Preview", bold: true))
        add(sizes).onChange = { [unowned self] _ in preview.redraw() }
        add(preview).onDraw = { [unowned self] cairo, _ in drawPreview(cairo) }
    }

    override func load() {
        choices = FontChoice.choices { app.resource($0) }
        old = FontChoice.index(in: choices, systemFont: app.resource("systemFont"), userFont: app.resource("userFont"))
        let hasFont = app.resource("userFont") != nil
        sizes.replace(choices.enumerated().map { index, choice in choice.pixelSize.map(String.init) ?? "\(index + 1)" },
                      selected: [old ?? min(FontChoice.defaultIndex, choices.count - 1)])
        // With no font set the session has its default, which is in the list.
        guard old == nil, hasFont, !hasWarned else { return }
        hasWarned = true
        app.mailbox.post { [weak self] in
            self?.inform("The font that is currently used for your desktop is not available in the Size list. If a new font is selected "
                + "and applied, you will not be able to return to the current font using the Style Manager - Font dialog.")
        }
    }

    override func apply() -> Bool {
        guard let row = sizes.selected.first, row != old else { return true }
        app.add(resources: choices[row].resources)
        app.session.set(.font, choices[row].resources)
        MessageForm(app.forms, owner: app.main, title: "Notice",
                    text: "The changes to fonts will show up in some applications the next time they are started. Other applications, "
                        + "such as file manager and application manager, will not show the font changes until you Exit the desktop "
                        + "and then log back in.")
        return true
    }

    private func drawPreview(_ cairo: OpaquePointer) {
        let frame = preview.frame, style = ControlStyle.standard
        CairoDrawing.fill(cairo, frame, style.fieldBorder)
        CairoDrawing.fill(cairo, frame.insetBy(1, 1), style.fieldFill)
        let size = Double(sizes.selected.first.flatMap { choices[$0].pixelSize } ?? 14)
        var y = Double(frame.y + 8)
        for (name, family) in [("System", "Sans"), ("User", "Monospace")] {
            Controls.label(cairo, name, x: Double(frame.x + 10), y: y + 12, size: 11, color: style.disabledText)
            CairoDrawing.font(cairo, family, size: size)
            CairoDrawing.setSource(cairo, style.fieldText)
            CairoDrawing.showText(cairo, Self.sample, x: Double(frame.x + 10), y: y + 20 + size)
            y += 60
        }
    }
}

/// Dtwm.c
final class WindowDialog: StyleDialog {
    private let focus = FormRadioGroup(x: margin + 10, y: 34, width: 310, ["Point In Window To Make Active", "Click In Window To Make Active"], selected: 1)
    private let raise = FormCheckBox(PixelRect(x: margin + 10, y: 84, width: 310, height: 22), "Raise Window When Made Active", isOn: false)
    private let primaries = FormCheckBox(PixelRect(x: margin + 10, y: 106, width: 310, height: 22), "Allow Primary Windows On Top", isOn: true)
    private let opaque = FormCheckBox(PixelRect(x: margin + 10, y: 128, width: 310, height: 22), "Show Contents During Move", isOn: true)
    private let icons = FormRadioGroup(x: margin + 10, y: 188, width: 310, ["Use Icon Box", "Place On Workspace"], selected: 1)
    private var old = WindowBehavior()

    init(_ app: StyleApp) {
        super.init(app, .window, width: 370, height: 246, hasDefault: true)
        add(FormGroup(PixelRect(x: margin, y: 12, width: 342, height: 144), "Window Behavior"))
        add(FormGroup(PixelRect(x: margin, y: 166, width: 342, height: 72), "Window Icons"))
        for control in [focus, raise, primaries, opaque, icons] as [FormControl] { add(control) }
    }

    private var current: WindowBehavior {
        get {
            var behavior = WindowBehavior()
            behavior.followsPointer = focus.selected == 0
            (behavior.raisesOnFocus, behavior.primariesOnTop, behavior.movesOpaque) = (raise.isOn, primaries.isOn, opaque.isOn)
            behavior.usesIconBox = icons.selected == 0
            return behavior
        }
        set {
            focus.selected = newValue.followsPointer ? 0 : 1
            (raise.isOn, primaries.isOn, opaque.isOn) = (newValue.raisesOnFocus, newValue.primariesOnTop, newValue.movesOpaque)
            icons.selected = newValue.usesIconBox ? 0 : 1
        }
    }

    override func load() {
        old = WindowBehavior { app.resource(["dtwm", $0], ["Dtwm", $0.prefix(1).uppercased() + $0.dropFirst()]) }
        current = old
    }
    override func restoreDefaults() { current = WindowBehavior() }

    override func apply() -> Bool {
        let text = current.resources(changedFrom: old)
        if text.isEmpty { return true }
        MessageForm(app.forms, owner: self, title: "Warning",
                    text: "The workspace manager must be restarted in order for your changes to take effect.\n"
                        + "Press OK to restart the workspace manager or Cancel to reset the changes.", buttons: ["OK", "Cancel"]) { [self] answer in
            guard answer == 0 else { return current = old }
            app.add(resources: text)
            hide()
            if !app.workspaces.request("f.restart") { inform("The workspace manager is not running. The changes take effect when it starts.") }
        }
        return false
    }
}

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
