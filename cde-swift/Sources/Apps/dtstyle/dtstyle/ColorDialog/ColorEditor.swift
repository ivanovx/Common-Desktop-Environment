import CCairo
import CDEGeometry
import CX11
import DtStyleCore
import DtSvcCore
import MotifControls
import MotifGraphics
import MotifTheme
import MotifX11

final class ColorEditor: FormWindow {
    private let app: StyleApp
    private let old: RGB
    private var hsv: HSV
    private var sliders: [FormSlider] = []
    private var keepsAlive: ColorEditor?
    private var isGrabbing = false

    @discardableResult
    init(_ app: StyleApp, owner: FormWindow, title: String, color: RGB, done: @escaping (RGB) -> Void) {
        self.app = app
        old = color
        hsv = HSV(color)
        super.init(app.forms, title: title, width: 420, height: 268, owner: owner, modal: true)
        keepsAlive = self
        add(FormGroup(PixelRect(x: 14, y: 8, width: 392, height: 78), "Color Sample"))
        let sample = add(FormCanvas(PixelRect(x: 26, y: 30, width: 240, height: 46)))
        sample.onDraw = { [unowned self] cairo, _ in
            for (index, entry) in [("Old", old), ("New", hsv.rgb)].enumerated() {
                let box = PixelRect(x: 26 + index * 120, y: 30, width: 120, height: 46)
                CairoDrawing.fill(cairo, box, RGBColor(entry.1))
                Controls.label(cairo, entry.0, x: Double(box.x + 8), y: Double(box.y + 28), size: 12,
                               color: RGBColor(MotifColorCalculation.derive(from: entry.1).foreground))
            }
        }
        add(FormButton(PixelRect(x: 284, y: 40, width: 108, height: 25), "Grab Color") { [unowned self] in grab() })
        for (index, part) in [("Hue", 359), ("Red", 255), ("Green", 255), ("Blue", 255)].enumerated() {
            let slider = add(FormSlider(PixelRect(x: 14, y: 96 + index * 28, width: 392, height: 24), part.0, range: 0...part.1, value: 0,
                                        titleWidth: 56, valueWidth: 34))
            slider.onDrag = { [unowned self] _ in
                if index == 0 {
                    hsv.hue = Double(slider.value)
                    // A grey has no hue to turn.
                    if hsv.saturation == 0 { hsv.saturation = 0.4 }
                } else {
                    hsv = HSV(RGB(red: channel(1), green: channel(2), blue: channel(3)))
                }
                showSliders()
                sample.redraw()
            }
            sliders.append(slider)
        }
        addButtons(y: 226) { [unowned self] isOK in
            let color = hsv.rgb
            let isSame = sliders.map(\.value) == Self.values(HSV(old))
            hide()
            // 8 bits are shown of 16: without a change the rest stays too.
            if isOK { done(isSame ? old : color) }
            keepsAlive = nil
        }
        self.sample = sample
        showSliders()
        show()
    }

    private weak var sample: FormCanvas?
    private func channel(_ index: Int) -> UInt16 { UInt16(sliders[index].value * 257) }
    private static func values(_ hsv: HSV) -> [Int] {
        let color = hsv.rgb
        return [Int(hsv.hue)] + [color.red, color.green, color.blue].map { Int($0 >> 8) }
    }
    private func showSliders() { for (slider, value) in zip(sliders, Self.values(hsv)) { slider.value = value } }

    // MARK: a colour from the screen

    private func grab() {
        let crosshair = XCreateFontCursor(app.display, 34)
        defer { XFreeCursor(app.display, crosshair) }
        // GrabModeAsync, CurrentTime
        isGrabbing = XGrabPointer(app.display, window, 0, UInt32(XEventMask.buttonPress), 1, 1, 0, crosshair, 0) == 0
        if !isGrabbing { MessageForm(app.forms, owner: self, title: "Error", text: "Warning, couldn't grab pointer.") }
    }

    override func handle(_ event: inout XEvent) -> Bool {
        guard isGrabbing, event.type == XEventKind.buttonPress else { return super.handle(&event) }
        isGrabbing = false
        XUngrabPointer(app.display, 0)
        if event.xbutton.button == 1, let color = pixel(x: event.xbutton.x_root, y: event.xbutton.y_root) {
            hsv = HSV(color)
            showSliders()
            sample?.redraw()
        }
        return true
    }

    private func pixel(x: Int32, y: Int32) -> RGB? {
        let allPlanes = UInt.max, zPixmap: Int32 = 2
        guard let image = XGetImage(app.display, app.root, x, y, 1, 1, allPlanes, zPixmap) else { return nil }
        defer { _ = image.pointee.f.destroy_image(image) }
        var color = XColor()
        color.pixel = image.pointee.f.get_pixel(image, 0, 0)
        XQueryColor(app.display, XDefaultColormap(app.display, app.forms.screen), &color)
        return RGB(red: color.red, green: color.green, blue: color.blue)
    }
}
