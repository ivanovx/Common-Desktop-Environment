// Palettes (ColorMain.c, ColorPalette.c, ColorAdd.c, ColorDelete.c) and the
// colour editor (ColorEdit.c).

import CCairo
import CX11
import DtStyleCore
import DtSvcCore
import MotifControls
import MotifGraphics
import MotifTheme
import MotifX11

extension RGBColor {
    init(_ color: RGB) { self.init(red: Double(color.red) / 65535, green: Double(color.green) / 65535, blue: Double(color.blue) / 65535) }
}

final class ColorDialog: StyleDialog {
    private var store = PaletteStore(), palettes: [Palette] = [], titles: [String: String] = [:]
    /// Colours that were changed here and are not saved yet.
    private var modified = Set<String>()
    private var use = ColorUse.standard, oldUse = ColorUse.standard, oldPalette: String?
    private let list = FormList(PixelRect(x: margin, y: 34, width: 190, height: 188), [])
    private let colors = FormCanvas(PixelRect(x: 218, y: 34, width: 188, height: 152))
    private var selectedColor = 0
    private static let cell = (width: 47, height: 47)

    init(_ app: StyleApp) {
        super.init(app, .color, width: 420, height: 270)
        add(FormLabel(PixelRect(x: margin, y: 12, width: 190, height: 17), "Palettes", bold: true))
        add(list).onChange = { [unowned self] _ in paletteChanged() }
        add(colors).onDraw = { [unowned self] in drawColors($0, focused: $1) }
        colors.onClick = { [unowned self] x, y, _ in
            let index = x / Self.cell.width + y / Self.cell.height * 4
            guard index < use.colorCount else { return }
            if index == selectedColor { modify() } else { selectedColor = index }
            colors.redraw()
        }
        colors.onKey = { [unowned self] in colorKey($0) }
        let buttons: [(String, () -> Void)] = [
            ("Add...", { [unowned self] in addPalette() }), ("Delete...", { [unowned self] in deletePalette() }),
            ("Modify...", { [unowned self] in modify() }),
        ]
        for (index, button) in buttons.enumerated() {
            add(FormButton(PixelRect(x: margin + index * 98, y: 236, width: 92, height: 25), button.0, action: button.1))
        }
        add(FormButton(PixelRect(x: 218, y: 196, width: 188, height: 25), "Number Of Colors...") { [unowned self] in chooseUse() })
    }

    private var screen: Int { Int(app.forms.screen) }
    private func colorResource(_ name: String) -> String? {
        app.resource(["dtsession", "\(screen)", name], ["ColorServer", "\(screen)", name.prefix(1).uppercased() + name.dropFirst()])
    }

    override func load() {
        let extra = (app.resource("paletteDirectories") ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        store = PaletteStore(environment: app.environment, extraDirectories: extra)
        titles = store.titles()
        palettes = store.load(showsMonochrome: XDefaultDepth(app.display, app.forms.screen) < 2)
        modified = []
        use = ColorUse(resource: colorResource("colorUse"))
        oldUse = use
        oldPalette = colorResource("colorPalette").map { $0.hasSuffix(".dp") ? String($0.dropLast(3)) : $0 }
        showPalettes(selecting: oldPalette ?? "Default")
        if palettes.isEmpty {
            app.mailbox.post { [weak self] in self?.inform("There are no palette files in \(self?.store.systemDirectories.first ?? "").", title: "Error") }
        }
    }

    private func showPalettes(selecting name: String) {
        let row = palettes.firstIndex { $0.name == name } ?? palettes.firstIndex { $0.name == "Default" } ?? 0
        list.replace(palettes.map { titles[$0.name] ?? $0.name }, selected: palettes.isEmpty ? [] : [row])
        paletteChanged()
    }

    private func paletteChanged() {
        selectedColor = min(selectedColor, use.colorCount - 1)
        colors.redraw()
    }

    private var row: Int? { list.selected.first.flatMap { palettes.indices.contains($0) ? $0 : nil } }

    // MARK: colours

    /// Each button looks as a control in its colour will.
    private func drawColors(_ cairo: OpaquePointer, focused: Bool) {
        guard let row else { return }
        for index in 0..<use.colorCount {
            let color = palettes[row].colors[index], derived = MotifColorCalculation.derive(from: color)
            let cell = PixelRect(x: colors.frame.x + index % 4 * Self.cell.width, y: colors.frame.y + index / 4 * Self.cell.height,
                                 width: Self.cell.width, height: Self.cell.height)
            if index == selectedColor { Controls.focusRing(cairo, cell.insetBy(1, 1)) }
            let box = cell.insetBy(4, 4)
            CairoDrawing.fill(cairo, box, RGBColor(derived.bottomShadow))
            CairoDrawing.fill(cairo, PixelRect(x: box.x, y: box.y, width: box.width - 2, height: box.height - 2), RGBColor(derived.topShadow))
            CairoDrawing.fill(cairo, box.insetBy(2, 2), RGBColor(color))
            if focused, index == selectedColor { Controls.focusRing(cairo, box.insetBy(5, 5)) }
        }
    }

    private func colorKey(_ key: FormKey) -> Bool {
        let target: Int
        switch key.symbol {
        case .left: target = selectedColor - 1
        case .right: target = selectedColor + 1
        case .up: target = selectedColor - 4
        case .down: target = selectedColor + 4
        case .space: modify(); return true
        default: return false
        }
        if (0..<use.colorCount).contains(target) { selectedColor = target; colors.redraw() }
        return true
    }

    private func modify() {
        guard let row else { return }
        let index = selectedColor
        ColorEditor(app, owner: self, title: "Style Manager - Modify Color", color: palettes[row].colors[index]) { [self] color in
            guard color != palettes[row].colors[index] else { return }
            palettes[row].colors[index] = color
            modified.insert(palettes[row].name)
            colors.redraw()
        }
    }

    // MARK: palettes

    private func addPalette() {
        guard let row else { return }
        NameForm(app, owner: self) { [self] name in
            switch PaletteStore.problem(withName: name) {
            case .empty: return
            case .badCharacter:
                return inform("The palette name cannot contain\nthese characters:\n\n<space> * : ( ) [ ] { } < > ! | \" / \\ ~", title: "Error")
            case .tooLong:
                return inform("The palette name must be\n\(PaletteStore.maximumNameLength) characters or less.", title: "Error")
            case nil: break
            }
            let new = Palette(name: name, colors: palettes[row].colors)
            guard palettes.contains(where: { $0.name == name }) else { return save(new) }
            MessageForm(app.forms, owner: self, title: "Warning",
                        text: "A palette named '\(name)' already exists.\nThis new palette will overwrite the old one.\nIs this what you want to do?",
                        buttons: ["OK", "Cancel"]) { [self] in if $0 == 0 { save(new) } }
        }
    }

    private func save(_ palette: Palette) {
        guard write(palette) else { return }
        palettes.removeAll { $0.name == palette.name }
        palettes.append(palette)
        palettes.sort { $0.name < $1.name }
        modified.remove(palette.name)
        showPalettes(selecting: palette.name)
    }

    private func write(_ palette: Palette) -> Bool {
        do { try store.save(palette) } catch {
            inform("Could not write \(store.userDirectory)/\(palette.fileName).\n\(error.localizedDescription)", title: "Error")
            return false
        }
        return true
    }

    private func deletePalette() {
        guard let row else { return }
        guard palettes.count > 1 else { return inform("Can't delete the last palette.", title: "Error") }
        let name = palettes[row].name
        MessageForm(app.forms, owner: self, title: "Warning", text: "Delete palette '\(titles[name] ?? name)'?", buttons: ["OK", "Cancel"]) { [self] answer in
            guard answer == 0 else { return }
            do { try store.delete(name) } catch {
                return inform("Unable to delete '\(name)'.\n\(error.localizedDescription)", title: "Error")
            }
            palettes.removeAll { $0.name == name }
            modified.remove(name)
            showPalettes(selecting: palettes[min(row, palettes.count - 1)].name)
        }
    }

    private func chooseUse() {
        UseForm(app, owner: self, use: use) { [self] in
            use = $0
            paletteChanged()
        }
    }

    // MARK: ending

    override func apply() -> Bool {
        guard let row else { return true }
        let palette = palettes[row]
        for palette in palettes where modified.contains(palette.name) {
            guard write(palette) else { return false }
        }
        let isOther = palette.name != oldPalette || modified.contains(palette.name)
        modified = []
        guard isOther || use != oldUse else { return true }
        let writesColors = app.resource("writeXrdbColors")?.lowercased() != "false"
        var text = ColorResources.text(palette, use: use, screen: screen, writesColors: writesColors)
        if use != oldUse { text += ColorResources.text(use, screen: screen) }
        app.add(resources: text)
        MessageForm(app.forms, owner: app.main, title: "Notice", text: (isOther ? "The selected palette" : "The new Color Use value")
            + " will take effect\nat your next session.")
        return true
    }
}

/// Asks for the name of a new palette.
private final class NameForm: FormWindow {
    private var keepsAlive: NameForm?
    private let field = FormField(PixelRect(x: 16, y: 36, width: 268, height: 25))

    @discardableResult
    init(_ app: StyleApp, owner: FormWindow, done: @escaping (String) -> Void) {
        super.init(app.forms, title: "Add Palette", width: 300, height: 112, owner: owner, modal: true)
        keepsAlive = self
        add(FormLabel(PixelRect(x: 16, y: 14, width: 268, height: 17), "New palette name:"))
        add(field)
        let finish = { [unowned self] (isOK: Bool) in
            let name = field.text
            hide()
            if isOK { done(name) }
            keepsAlive = nil
        }
        addButtons(y: 74, finish)
        show()
    }
}

/// How many colours the desktop takes.
private final class UseForm: FormWindow {
    private var keepsAlive: UseForm?

    @discardableResult
    init(_ app: StyleApp, owner: FormWindow, use: ColorUse, done: @escaping (ColorUse) -> Void) {
        let uses = ColorUse.allCases
        super.init(app.forms, title: "Number Of Colors", width: 320, height: 200, owner: owner, modal: true)
        keepsAlive = self
        add(FormLabel(PixelRect(x: 16, y: 14, width: 280, height: 17), "Number Of Colors To Use:", bold: true))
        let choice = add(FormRadioGroup(x: 24, y: 38, width: 280, uses.map(\.title), selected: uses.firstIndex(of: use) ?? 0))
        addButtons(y: 162) { [unowned self] isOK in
            let use = uses[choice.selected]
            hide()
            if isOK { done(use) }
            keepsAlive = nil
        }
        show()
    }
}

extension FormWindow {
    /// OK and Cancel of a small form.
    func addButtons(y: Int, _ finish: @escaping (Bool) -> Void) {
        let left = (surface.width - 2 * 92 - 12) / 2
        add(FormButton(PixelRect(x: left, y: y, width: 92, height: 25), "OK") { finish(true) })
        add(FormButton(PixelRect(x: left + 104, y: y, width: 92, height: 25), "Cancel") { finish(false) })
        defaultAction = { finish(true) }
        cancelAction = { finish(false) }
    }
}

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
