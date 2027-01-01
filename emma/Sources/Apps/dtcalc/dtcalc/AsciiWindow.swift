import EDSGeometry
import DtCalcCore
import Foundation
import MotifControls
import MotifGraphics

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
