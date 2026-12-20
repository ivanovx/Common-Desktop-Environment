// Keyboard, beep and mouse. The server gets every change at once, so the user
// can try it; Cancel gives the old settings back.

import CCairo
import CX11
import DtStyleCore
import MotifControls
import MotifGraphics
import MotifTheme

// XChangeKeyboardControl
private enum KeyboardMask {
    static let click: UInt = 1 << 0, bellPercent: UInt = 1 << 1, bellPitch: UInt = 1 << 2, bellDuration: UInt = 1 << 3, autoRepeat: UInt = 1 << 7
}

private func keyboardState(_ display: OpaquePointer) -> XKeyboardState {
    var state = XKeyboardState()
    XGetKeyboardControl(display, &state)
    return state
}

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

/// Mouse.c
final class MouseDialog: StyleDialog {
    private let hands = FormRadioGroup(x: margin + 130, y: 14, width: 240, ["Right", "Left"], selected: 0, vertical: false)
    private let button2 = FormRadioGroup(x: margin + 130, y: 42, width: 240, ["Transfer", "Adjust"], selected: 0, vertical: false)
    private let doubleClick = FormSlider(PixelRect(x: margin, y: 74, width: 372, height: 24), "Double-Click", range: 1...10, value: 5) {
        "\($0 / 10).\($0 % 10) sec"
    }
    private let acceleration = FormSlider(PixelRect(x: margin, y: 106, width: 372, height: 24), "Acceleration", range: 0...10, value: 2)
    private let threshold = FormSlider(PixelRect(x: margin, y: 138, width: 372, height: 24), "Threshold", range: 0...15, value: 4)
    private let test = FormCanvas(PixelRect(x: 402, y: 14, width: 124, height: 148))

    private var pointer = PointerSettings(map: [1, 2, 3], acceleration: 2, threshold: 4, doubleClick: PointerSettings.defaultDoubleClick)
    private var old: (pointer: PointerSettings, transfers: Bool, number: Int32, denominator: Int32)?
    private var informed = Set<String>()
    private var lastClick: Time?, isDouble = false

    init(_ app: StyleApp) {
        super.init(app, .mouse, width: 540, height: 176, hasDefault: true)
        add(FormLabel(PixelRect(x: margin, y: 18, width: 120, height: 17), "Handedness:"))
        add(FormLabel(PixelRect(x: margin, y: 46, width: 120, height: 17), "Button 2:"))
        add(hands).onChange = { [unowned self] in
            test.redraw()
            informOnce("The right and left mouse buttons will swap functions immediately after you click on OK.\n"
                + "The “Test Double-Click” picture in the Mouse window shows the current handedness by the positions of Button 1 and Button 3.")
        }
        add(button2).onChange = { [unowned self] in
            informOnce(button2.selected == 0
                ? "If you click on OK, mouse button 2 will be set to “transfer” (drag) at your next session."
                : "If you click on OK, mouse button 2 will be set to “adjust” at your next session. Button 2 may be used to adjust "
                    + "text and list selections. Transfer actions (drag) on text and lists will require the use of Button 1.")
        }
        add(doubleClick)
        for slider in [acceleration, threshold] { add(slider).onChange = { [unowned self] _ in sendMotion() } }
        add(test).onDraw = { [unowned self] cairo, _ in drawTest(cairo) }
        test.onClick = { [unowned self] _, _, time in
            let limit = Time(doubleClick.value * PointerSettings.doubleClickUnit)
            let isSecond = lastClick.map { time >= $0 && time - $0 <= limit } ?? false
            if isSecond { isDouble.toggle() }
            lastClick = isSecond ? nil : time
            test.redraw()
        }
    }

    private func informOnce(_ text: String) { if informed.insert(text).inserted { inform(text) } }

    private func sendMotion() { XChangePointerControl(app.display, 1, 1, Int32(acceleration.value), 1, Int32(threshold.value)) }

    override func load() {
        var number: Int32 = 0, denominator: Int32 = 0, limit: Int32 = 0
        XGetPointerControl(app.display, &number, &denominator, &limit)
        var map = [UInt8](repeating: 0, count: 256)
        let count = Int(XGetPointerMapping(app.display, &map, 256))
        let milliseconds = app.resource(["dtstyle", "multiClickTime"], ["Dtstyle", "MultiClickTime"])
            .flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? PointerSettings.defaultDoubleClick
        pointer = PointerSettings(map: Array(map.prefix(count)), acceleration: Int(number) / max(1, Int(denominator)), threshold: Int(limit),
                                  doubleClick: milliseconds)
        hands.selected = pointer.isLeftHanded ? 1 : 0
        button2.selected = PointerSettings.button2Transfers(app.resource(["dtstyle", "enableBtn1Transfer"], ["Dtstyle", "EnableBtn1Transfer"])) ? 0 : 1
        doubleClick.value = milliseconds / PointerSettings.doubleClickUnit
        acceleration.value = pointer.acceleration
        threshold.value = pointer.threshold
        old = (pointer, button2.selected == 0, number, denominator)
    }

    override func restoreDefaults() {
        hands.selected = 0
        button2.selected = 0
        doubleClick.value = PointerSettings.defaultDoubleClick / PointerSettings.doubleClickUnit
        XChangePointerControl(app.display, 1, 1, -1, -1, -1)
        var number: Int32 = 0, denominator: Int32 = 0, limit: Int32 = 0
        XGetPointerControl(app.display, &number, &denominator, &limit)
        acceleration.value = Int(number) / max(1, Int(denominator))
        threshold.value = Int(limit)
        test.redraw()
    }

    override func restore() {
        guard let old, acceleration.value != old.pointer.acceleration || threshold.value != old.pointer.threshold else { return }
        XChangePointerControl(app.display, 1, 1, old.number, old.denominator, Int32(old.pointer.threshold))
    }

    override func apply() -> Bool {
        guard let old else { return true }
        pointer.isLeftHanded = hands.selected == 1
        pointer.acceleration = acceleration.value
        pointer.threshold = threshold.value
        let milliseconds = doubleClick.value * PointerSettings.doubleClickUnit
        if abs(milliseconds - old.pointer.doubleClick) >= PointerSettings.doubleClickUnit { pointer.doubleClick = milliseconds }

        if pointer.map != old.pointer.map, XSetPointerMapping(app.display, pointer.map, Int32(pointer.map.count)) != 0 { // MappingBusy
            pointer.map = old.pointer.map
            inform("The mouse buttons cannot be changed while one of them is pressed.")
            return false
        }
        if (button2.selected == 0) != old.transfers { app.add(resources: PointerSettings.button2Resource(transfers: button2.selected == 0)) }
        if pointer != old.pointer { app.session.set(.pointer, pointer.property) }
        if pointer.doubleClick != old.pointer.doubleClick {
            app.add(resources: pointer.doubleClickResource)
            MessageForm(app.forms, owner: app.main, title: "Notice",
                        text: "The new double-click time will take effect as applications are restarted.")
        }
        return true
    }

    /// A mouse with the numbers of its buttons; its body changes colour with
    /// each double click.
    private func drawTest(_ cairo: OpaquePointer) {
        let frame = test.frame, style = ControlStyle.standard
        CairoDrawing.fill(cairo, frame, style.divider)
        CairoDrawing.fill(cairo, frame.insetBy(1, 1), style.fieldFill)
        let x = Double(frame.x) + 32, y = Double(frame.y) + 12, width = 60.0, height = 86.0
        CairoDrawing.roundedRectangle(cairo, x: x + 0.5, y: y + 0.5, width: width, height: height, radius: 14)
        CairoDrawing.setSource(cairo, isDouble ? style.menuSelection : style.buttonBottom)
        cairo_fill_preserve(cairo)
        CairoDrawing.setSource(cairo, style.buttonBorder)
        cairo_set_line_width(cairo, 1)
        cairo_stroke(cairo)
        for line in [(x + 20.5, y, x + 20.5, y + 34), (x + 40.5, y, x + 40.5, y + 34), (x, y + 34.5, x + width, y + 34.5)] {
            cairo_move_to(cairo, line.0, line.1)
            cairo_line_to(cairo, line.2, line.3)
        }
        cairo_stroke(cairo)
        for (index, number) in (hands.selected == 0 ? ["1", "2", "3"] : ["3", "2", "1"]).enumerated() {
            Controls.label(cairo, number, x: x + 7 + Double(index) * 20, y: y + 22, size: 12, bold: true, color: isDouble ? style.menuSelectedText : nil)
        }
        for (index, line) in ["Test", "Double-Click"].enumerated() {
            Controls.label(cairo, line, x: Double(frame.x) + (Double(frame.width) - TextLayout.width(line, size: 12)) / 2,
                           y: Double(frame.y + 120 + index * 16), size: 12)
        }
    }
}
