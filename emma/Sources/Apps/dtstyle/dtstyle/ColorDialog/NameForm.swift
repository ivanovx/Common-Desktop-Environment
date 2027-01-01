import EDSGeometry
import CX11
import DtSvcCore
import MotifControls
import MotifGraphics

/// Asks for the name of a new palette.
final class NameForm: FormWindow {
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
