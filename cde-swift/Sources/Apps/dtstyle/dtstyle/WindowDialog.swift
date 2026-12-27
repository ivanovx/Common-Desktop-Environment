import CDEGeometry
import DtStyleCore
import DtSvcCore
import MotifControls
import MotifGraphics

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
