import CDEGeometry
import CX11
import DtStyleCore
import MotifControls
import MotifGraphics

/// Audio.c
final class BeepDialog: StyleDialog {
    private let volume = FormSlider(PixelRect(x: margin, y: 14, width: 372, height: 24), "Volume", range: 0...100, value: 0) { "\($0) %" }
    private let tone = FormSlider(PixelRect(x: margin, y: 46, width: 372, height: 24), "Tone", range: BellSettings.pitchRange, value: 400) { "\($0) Hz" }
    private let duration = FormSlider(PixelRect(x: margin, y: 78, width: 372, height: 24), "Duration", range: 0...BellSettings.maximumDuration,
                                      value: 1) { "\($0 / 10).\($0 % 10) sec" }
    private var old = BellSettings(percent: 0, pitch: 0, milliseconds: 0)

    init(_ app: StyleApp) {
        super.init(app, .beep, width: 400, height: 116, hasDefault: true)
        for slider in [volume, tone, duration] {
            add(slider).onChange = { [unowned self] _ in
                send(current)
                XBell(app.display, 0)
            }
        }
    }

    private var current: BellSettings {
        BellSettings(percent: volume.value, pitch: tone.value, milliseconds: duration.value * BellSettings.durationUnit)
    }

    private func send(_ settings: BellSettings) {
        var control = XKeyboardControl()
        control.bell_percent = Int32(settings.percent)
        control.bell_pitch = Int32(settings.pitch)
        control.bell_duration = Int32(settings.milliseconds)
        XChangeKeyboardControl(app.display, KeyboardMask.bellPercent | KeyboardMask.bellPitch | KeyboardMask.bellDuration, &control)
    }

    /// What the server has, in the steps of the sliders.
    private func read() -> BellSettings {
        let state = keyboardState(app.display)
        return BellSettings(percent: Int(state.bell_percent), pitch: Int(state.bell_pitch), milliseconds: Int(state.bell_duration))
    }
    private func show(_ settings: BellSettings) {
        volume.value = settings.percent
        tone.value = settings.pitch
        duration.value = (settings.milliseconds + BellSettings.durationUnit / 2) / BellSettings.durationUnit
    }

    private var shown = BellSettings(percent: 0, pitch: 0, milliseconds: 0)
    override func load() {
        old = read()
        show(old)
        shown = current
    }
    override func apply() -> Bool {
        if current != shown { app.session.set(.bell, current.property) }
        return true
    }
    override func restore() { if current != shown { send(old) } }
    override func restoreDefaults() {
        send(BellSettings(percent: -1, pitch: -1, milliseconds: -1))
        show(read())
        XBell(app.display, 0)
    }
}
