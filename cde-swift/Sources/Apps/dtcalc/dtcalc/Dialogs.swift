import DtCalcCore
import Foundation
import MotifControls
import MotifGraphics

/// The memory or the financial registers (`dtcalc_initialize_rframe`).
final class RegisterWindow: FormWindow {
    private var names: [FormLabel] = [], values: [FormLabel] = []
    private let isFinancial: Bool

    init(_ context: FormContext, owner: CalcWindow, financial: Bool) {
        isFinancial = financial
        let rows = financial ? 6 : 10, width = 300
        super.init(context, title: financial ? "Financial Registers" : "Memory Registers", width: width, height: 16 + rows * 20 + 50, owner: owner)
        for row in 0..<rows {
            let y = 12 + row * 20
            names.append(add(FormLabel(PixelRect(x: 14, y: y, width: 110, height: 18), "")))
            values.append(add(FormLabel(PixelRect(x: 124, y: y, width: width - 138, height: 18), "")))
        }
        let close = add(FormButton(PixelRect(x: (width - 92) / 2, y: surface.height - 36, width: 92, height: 25), "Close") { [unowned self] in hide() })
        defaultAction = { close.activate() }
        cancelAction = { [unowned self] in hide() }
        update(owner.engine)
        if owner.isShown { place(x: owner.position.x + owner.surface.width + 12, y: owner.position.y) }
    }

    func update(_ engine: CalcEngine) {
        for (index, (name, value)) in zip(names, values).enumerated() {
            name.text = isFinancial ? CalcEngine.financialNames[index] : "Register \(index):"
            let text = isFinancial ? engine.label(ofFinancial: index) : engine.text(engine.memory[index])
            // Numbers stand at the right edge.
            let room = Double(value.frame.width) - TextLayout.width(text, size: 12)
            value.text = String(repeating: " ", count: max(0, Int(room / TextLayout.width(" ", size: 12)))) + text
        }
    }
}

/// "Enter Constants" and "Enter Functions" (`create_cfframe`,
/// `write_cf_value`).
final class DefinitionWindow: FormWindow {
    init(_ context: FormContext, owner: FormWindow, kind: CalcDefinitions.Kind, store: @escaping (Int, CalcEngine.Definition) -> Void,
         exists: @escaping (Int) -> Bool) {
        let isConstant = kind == .constant, width = 380
        super.init(context, title: isConstant ? "Enter Constant" : "Enter Function", width: width, height: 170, owner: owner)
        func row(_ y: Int, _ title: String) -> FormField {
            add(FormLabel(PixelRect(x: 14, y: y + 5, width: 130, height: 18), title))
            return add(FormField(PixelRect(x: 150, y: y, width: width - 164, height: 26)))
        }
        let number = row(14, isConstant ? "Constant no.:" : "Function no.:"), comment = row(48, "Description:"), value = row(82, isConstant ? "Value:" : "Function:")
        let ok = { [unowned self] in
            let typed = number.text.trimmingCharacters(in: .whitespaces)
            guard typed.count == 1, let index = typed.first?.wholeNumberValue else {
                MessageForm(context, owner: self, title: "Calculator - Error",
                            text: (isConstant ? "Invalid constant number." : "Invalid function number.") + "\nMust be in the range 0 - 9")
                return
            }
            let text = isConstant ? value.text.trimmingCharacters(in: .whitespaces) : CalcDefinitions.decode(value.text)
            if isConstant, CalcFormat.parse(text, base: .decimal) == nil {
                MessageForm(context, owner: self, title: "Calculator - Error", text: "Invalid constant value")
                return
            }
            let definition = CalcEngine.Definition(text, String(comment.text.prefix(40)))
            guard exists(index) else {
                hide()
                return store(index, definition)
            }
            MessageForm(context, owner: self, title: "Calculator - Warning",
                        text: "\(isConstant ? "Constant" : "Function") \(index) already exists.\nOkay to overwrite?", buttons: ["Yes", "No"]) { [unowned self] answer in
                guard answer == 0 else { return }
                hide()
                store(index, definition)
            }
        }
        add(FormButton(PixelRect(x: 60, y: 128, width: 92, height: 25), "OK", action: ok))
        add(FormButton(PixelRect(x: width - 152, y: 128, width: 92, height: 25), "Cancel") { [unowned self] in hide() })
        // Return goes from one field to the next, and the last one is OK.
        number.onReturn = { [unowned self] in focus(on: comment) }
        comment.onReturn = { [unowned self] in focus(on: value) }
        value.onReturn = ok
        cancelAction = { [unowned self] in hide() }
    }
}

/// "ASCII Convert": the code of a character (`show_ascii_frame`).
final class AsciiWindow: FormWindow {
    init(_ context: FormContext, owner: FormWindow, apply: @escaping (Int) -> Void) {
        super.init(context, title: "ASCII Convert", width: 300, height: 100, owner: owner)
        add(FormLabel(PixelRect(x: 14, y: 19, width: 90, height: 18), "Character:"))
        let field = add(FormField(PixelRect(x: 110, y: 14, width: 60, height: 26), maximumLength: 1))
        let convert = { [unowned field] in
            guard let scalar = field.text.unicodeScalars.first else { return }
            apply(Int(scalar.value))
        }
        field.onReturn = convert
        add(FormButton(PixelRect(x: 46, y: 60, width: 92, height: 25), "Apply", action: convert))
        add(FormButton(PixelRect(x: 162, y: 60, width: 92, height: 25), "Close") { [unowned self] in hide() })
        cancelAction = { [unowned self] in hide() }
    }
}
