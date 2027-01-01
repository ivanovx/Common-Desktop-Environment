import EDSGeometry
import DtCalcCore
import Foundation
import MotifControls
import MotifGraphics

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
