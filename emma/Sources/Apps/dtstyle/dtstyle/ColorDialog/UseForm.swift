import EDSGeometry
import DtStyleCore
import DtSvcCore
import MotifControls
import MotifGraphics

/// How many colours the desktop takes.
final class UseForm: FormWindow {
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
