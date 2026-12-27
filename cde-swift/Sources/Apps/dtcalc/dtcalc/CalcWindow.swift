import CCairo
import CDEGeometry
import CX11
import DtCalcCore
import Foundation
import MotifControls
import MotifDtSvc
import MotifGraphics
import MotifTheme
import MotifX11

/// The calculator: menus, the option menus, the display and the keys
/// (motif.c).
final class CalcWindow: FormWindow {
    private unowned let app: CalcApp
    private(set) var engine: CalcEngine
    private static let columns = 4, buttonWidth = 74, buttonHeight = 27, gap = 4, margin = 8

    private var modeMenu: FormOptionMenu!, baseMenu: FormOptionMenu!, notationMenu: FormOptionMenu!, angleMenu: FormOptionMenu!
    private var display: FormCanvas!
    private var upper: [FormButton?] = [], modeButtons: [FormButton] = [], lower: [FormButton] = []
    private var memoryWindow: RegisterWindow?, financialWindow: RegisterWindow?
    private var definitionWindow: DefinitionWindow?, asciiWindow: AsciiWindow?

    init(_ app: CalcApp, engine: CalcEngine, menuBar: Bool) {
        self.app = app
        self.engine = engine
        let width = Self.columns * Self.buttonWidth + (Self.columns - 1) * Self.gap + 2 * Self.margin
        let top = menuBar ? FormMenuBar.height : 0
        let height = top + Self.margin + 2 * 30 + 52 + 14 * (Self.buttonHeight + Self.gap) + Self.margin
        super.init(app.forms, title: "Calculator", width: width, height: height)
        if menuBar { add(FormMenuBar(width: width, [("Options", { [unowned self] in optionItems }), ("Help", { [unowned self] in helpItems })])) }
        layoutOptions(top: top + Self.margin, width: width)
        let displayTop = top + Self.margin + 60
        display = add(FormCanvas(PixelRect(x: Self.margin, y: displayTop, width: width - 2 * Self.margin, height: 44)))
        display.onDraw = { [unowned self] in drawDisplay($0, focused: $1) }
        layoutKeys(top: displayTop + 52)
        cancelAction = { [unowned app] in app.quit() }
        refresh()
    }

    // MARK: layout

    private func layoutOptions(top: Int, width: Int) {
        let half = (width - 2 * Self.margin - Self.gap) / 2
        func menu(_ column: Int, _ row: Int, _ labels: [String], _ selected: Int, _ change: @escaping (Int) -> Void) -> FormOptionMenu {
            let menu = add(FormOptionMenu(PixelRect(x: Self.margin + column * (half + Self.gap), y: top + row * 30, width: half, height: 26), labels,
                                          selected: selected))
            menu.onChange = change
            return menu
        }
        let settings = engine.settings
        modeMenu = menu(0, 0, CalcMode.allCases.map(\.label), settings.mode.rawValue) { [unowned self] index in change { $0.mode = CalcMode.allCases[index] } }
        baseMenu = menu(1, 0, NumberBase.allCases.map(\.label), settings.base.rawValue) { [unowned self] index in change { $0.base = NumberBase.allCases[index] } }
        notationMenu = menu(0, 1, Notation.allCases.map(\.label), settings.notation.rawValue) { [unowned self] index in
            change { $0.notation = Notation.allCases[index] }
        }
        angleMenu = menu(1, 1, AngleUnit.allCases.map(\.label), settings.angle.rawValue) { [unowned self] index in change { $0.angle = AngleUnit.allCases[index] } }
    }

    private func layoutKeys(top: Int) {
        func rect(_ index: Int) -> PixelRect {
            PixelRect(x: Self.margin + index % Self.columns * (Self.buttonWidth + Self.gap), y: top + index / Self.columns * (Self.buttonHeight + Self.gap),
                      width: Self.buttonWidth, height: Self.buttonHeight)
        }
        upper = CalcButtons.upper.enumerated().map { index, button in
            button.map { button in add(FormButton(rect(index), button.label) { [unowned self] in clicked(button.key, from: rect(index)) }) }
        }
        modeButtons = (0..<12).map { index in
            add(FormButton(rect(12 + index), "") { [unowned self] in
                let buttons = CalcButtons.mode(engine.settings.mode)
                if buttons.indices.contains(index) { clicked(buttons[index].key, from: rect(12 + index)) }
            })
        }
        lower = CalcButtons.lower.enumerated().map { index, button in
            add(FormButton(rect(24 + index), button.label) { [unowned self] in clicked(button.key, from: rect(24 + index)) })
        }
    }

    // MARK: input

    /// A key that waits for a number shows its choices under the button.
    private func clicked(_ key: Character, from rect: PixelRect) {
        let choices: [String]
        switch key {
        case "F": choices = (0..<10).map { engine.label(ofFunction: $0) }
        case "#": choices = (0..<10).map { engine.label(ofConstant: $0) }
        case "A": choices = (0..<10).map { "\($0) radix places" }
        case "S", "R", "X": choices = (0..<10).map { engine.label(ofMemory: $0) }
        default: return press(key)
        }
        press(key)
        guard !engine.isError, !engine.isCollecting else { return }
        let corner = position
        context.menus.open(choices.enumerated().map { index, label in
            FormMenuItem(label, isEnabled: key != "F" || !engine.functions[index].value.isEmpty) { [unowned self] in
                press(Character(String(index)))
            }
        }, x: corner.x + rect.x, y: corner.y + rect.maxY, time: 0, closed: { [unowned self] in
            // Closed without a choice: the key does not wait any more.
            app.scheduler.schedule("cancel", after: 0) { [weak self] in self?.cancelPending(key) }
        })
    }

    private func cancelPending(_ key: Character) {
        guard engine.operatorText.hasPrefix(CalcButtons.find(key)?.label ?? "?") else { return }
        press("\u{1b}")
    }

    func press(_ key: Character) {
        engine.press(key)
        if engine.wantsBell { XBell(context.display, 0) }
        if engine.wantsQuit { return app.quit() }
        if let notice = engine.notice { MessageForm(context, owner: self, title: "Calculator - Error", text: notice) }
        refresh()
    }

    private func change(_ body: (inout CalcEngine.Settings) -> Void) {
        engine.set(body)
        refresh()
    }

    /// Typing on the keyboard: the characters of the keys, and those with
    /// Ctrl. Ctrl+C and Ctrl+V copy and paste outside of the
    /// scientific mode only, as they are Cos and Pmt otherwise... so they
    /// are Shift+Ctrl here.
    override func preview(_ key: FormKey) -> Bool {
        if key.command == "c", key.isShift { context.clipboard.copy(CalcFormat.exact(engine.value)); return true }
        if key.command == "v", key.isShift {
            context.clipboard.paste { [weak self] text in
                guard let self else { return }
                if let number = CalcFormat.parse(text.trimmingCharacters(in: .whitespacesAndNewlines), base: engine.settings.base) {
                    engine.enter(number)
                    refresh()
                } else { XBell(context.display, 0) }
            }
            return true
        }
        if let letter = key.command { press(control(letter)); return true }
        switch key.symbol {
        case .backspace: press(control("h"))
        case .delete: press("\u{7f}")
        default:
            guard let text = key.text, text.count == 1, let character = text.first, character != " " else { return false }
            press(character)
        }
        return true
    }

    /// Return is "=", Escape forgets a waiting key.
    override func handle(_ event: inout XEvent) -> Bool {
        if event.type == XEventKind.keyPress, !context.menus.isOpen {
            switch XLookupKeysym(&event.xkey, 0) {
            case 0xff0d, 0xff8d: press("="); return true
            case 0xff1b: press("\u{1b}"); return true
            default: break
            }
        }
        return super.handle(&event)
    }

    // MARK: state

    func refresh() {
        let settings = engine.settings
        modeMenu.selected = settings.mode.rawValue
        baseMenu.selected = settings.base.rawValue
        notationMenu.selected = settings.notation.rawValue
        angleMenu.selected = settings.angle.rawValue
        angleMenu.isEnabled = settings.mode == .scientific
        let buttons = CalcButtons.mode(settings.mode), keys = engine.showsKeys
        func label(_ button: CalcButton) -> String { keys ? "\(button.keyName) - \(button.label)" : button.label }
        for (index, button) in modeButtons.enumerated() {
            button.isHidden = !buttons.indices.contains(index)
            if buttons.indices.contains(index) { button.label = label(buttons[index]) }
        }
        for (button, model) in zip(upper, CalcButtons.upper) { if let button, let model { button.label = label(model) } }
        let limit = engine.digitLimit
        for (button, model) in zip(lower, CalcButtons.lower) {
            button.label = label(model)
            if let digit = model.key.hexDigitValue, model.isDigit { button.isEnabled = digit < limit }
        }
        display.redraw()
        memoryWindow?.update(engine)
        financialWindow?.update(engine)
    }

    private func drawDisplay(_ cairo: OpaquePointer, focused: Bool) {
        let frame = display.frame, style = ControlStyle.standard
        Controls.textField(cairo, frame, text: "", showsCaret: false)
        let flags = [engine.isHyperbolic ? "HYP" : "", engine.isInverse ? "INV" : "", engine.operatorText].filter { !$0.isEmpty }.joined(separator: "  ")
        Controls.label(cairo, flags, x: Double(frame.x + 6), y: Double(frame.y + 13), size: 9, color: engine.isError ? RGBColor(hex: 0xB00020) : style.text)
        let size = 18.0, text = TextLayout.fit(engine.display, width: frame.width - 12, size: size)
        let width = TextLayout.width(text, size: size, family: "Monospace")
        CairoDrawing.font(cairo, "Monospace", size: size)
        CairoDrawing.setSource(cairo, style.fieldText)
        CairoDrawing.showText(cairo, text, x: Double(frame.maxX - 8) - width, y: Double(frame.maxY - 9))
    }

    // MARK: menus

    private var optionItems: [FormMenuItem] {
        [
            FormMenuItem("Memory Registers", isChecked: memoryWindow?.isShown == true) { [unowned self] in toggleRegisters(financial: false) },
            FormMenuItem("Financial Registers", isChecked: financialWindow?.isShown == true) { [unowned self] in toggleRegisters(financial: true) },
            FormMenuItem("ASCII Convert") { [unowned self] in
                asciiWindow = asciiWindow ?? AsciiWindow(context, owner: self) { [unowned self] number in
                    engine.enter(BigNumber(number))
                    refresh()
                }
                asciiWindow?.show()
            },
            .separator,
            FormMenuItem("Enter Functions") { [unowned self] in define(.function) },
            FormMenuItem("Enter Constants") { [unowned self] in define(.constant) },
            .separator,
            FormMenuItem("Copy Value", shortcut: "Ctrl+Shift+C") { [unowned self] in context.clipboard.copy(CalcFormat.exact(engine.value)) },
            FormMenuItem("Paste Value", shortcut: "Ctrl+Shift+V") { [unowned self] in _ = preview(Self.pasteKey) },
            .separator,
            FormMenuItem("Exit") { [unowned app] in app.quit() },
        ]
    }

    private static var pasteKey: FormKey {
        var key = FormKey(.other)
        key.command = "v"
        key.isShift = true
        return key
    }

    private var helpItems: [FormMenuItem] {
        [FormMenuItem("About Calculator") { [unowned self] in
            MessageForm(context, owner: self, title: "About Calculator",
                        text: "Calculator\nCommon Desktop Environment\n\nArithmetic with 55 digits. Keys: the character on each key (Keys shows them).")
        }]
    }

    func toggleRegisters(financial: Bool) {
        if financial {
            financialWindow = financialWindow ?? RegisterWindow(context, owner: self, financial: true)
            financialWindow!.isShown ? financialWindow!.hide() : financialWindow!.show()
        } else {
            memoryWindow = memoryWindow ?? RegisterWindow(context, owner: self, financial: false)
            memoryWindow!.isShown ? memoryWindow!.hide() : memoryWindow!.show()
        }
        refresh()
    }

    var showsRegisters: Bool { memoryWindow?.isShown == true }

    private func define(_ kind: CalcDefinitions.Kind) {
        definitionWindow?.hide()
        definitionWindow = DefinitionWindow(context, owner: self, kind: kind) { [unowned self] index, definition in
            app.store(kind, index, definition)
            if kind == .constant { engine.constants[index] = definition } else { engine.functions[index] = definition }
            refresh()
        } exists: { [unowned self] index in kind == .constant || !engine.functions[index].value.isEmpty }
        definitionWindow?.show()
    }
}

extension CalcButtons {
    /// Any button of the key, in any mode.
    static func find(_ key: Character) -> CalcButton? {
        (upper.compactMap { $0 } + lower + CalcMode.allCases.flatMap(mode)).first { $0.key == key }
    }
}
