// Palettes (ColorMain.c, ColorPalette.c, ColorAdd.c, ColorDelete.c) and the
// colour editor (ColorEdit.c).

import CCairo
import CDEGeometry
import CX11
import DtStyleCore
import DtSvcCore
import MotifControls
import MotifGraphics
import MotifTheme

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
