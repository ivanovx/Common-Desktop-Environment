import EDSGeometry
import CX11
import DtStyleCore
import MotifControls
import MotifGraphics

/// Keyboard.c
final class KeyboardDialog: StyleDialog {
    private let repeats = FormCheckBox(PixelRect(x: margin, y: 14, width: 200, height: 22), "Auto Repeat", isOn: true)
    private let click = FormSlider(PixelRect(x: margin, y: 46, width: 372, height: 24), "Click Volume", range: 0...100, value: 0) { "\($0) %" }
    private var old = KeyboardSettings(clickPercent: 0, repeats: true)

    init(_ app: StyleApp) {
        super.init(app, .keyboard, width: 400, height: 84, hasDefault: true)
        add(repeats).onChange = { [unowned self] in send(current) }
        add(click).onChange = { [unowned self] _ in send(current) }
    }

    private var current: KeyboardSettings { KeyboardSettings(clickPercent: click.value, repeats: repeats.isOn) }

    /// -1 gives the default of the server.
    private func send(clickPercent: Int, mode: Int32) {
        var control = XKeyboardControl()
        control.key_click_percent = Int32(clickPercent)
        control.auto_repeat_mode = mode
        XChangeKeyboardControl(app.display, KeyboardMask.click | KeyboardMask.autoRepeat, &control)
    }
    private func send(_ settings: KeyboardSettings) { send(clickPercent: settings.clickPercent, mode: settings.repeats ? 1 : 0) }

    override func load() {
        let state = keyboardState(app.display)
        old = KeyboardSettings(clickPercent: Int(state.key_click_percent), repeats: state.global_auto_repeat != 0)
        show(old)
    }
    private func show(_ settings: KeyboardSettings) {
        click.value = settings.clickPercent
        repeats.isOn = settings.repeats
    }

    override func apply() -> Bool {
        if current != old { app.session.set(.keyboard, current.property) }
        return true
    }
    override func restore() { if current != old { send(old) } }
    override func restoreDefaults() {
        send(clickPercent: -1, mode: 2)
        let state = keyboardState(app.display)
        show(KeyboardSettings(clickPercent: Int(state.key_click_percent), repeats: state.global_auto_repeat != 0))
    }
}
