import CDEGeometry
import Foundation
import MotifControls
import MotifGraphics

/// Go To Date (goto.c).
final class GoToWindow: FormWindow {
    @discardableResult
    init(_ app: CalendarApp, owner: CalendarWindow) {
        let field = FormField(PixelRect(x: 70, y: 14, width: 130, height: 26), app.text.short(owner.day), maximumLength: 10)
        super.init(app.forms, title: "Calendar : Go To Date", width: 300, height: 100, owner: owner)
        app.keep(self)
        add(FormLabel(PixelRect(x: 14, y: 18, width: 56, height: 18), "Date:"))
        add(field)
        let go: () -> Void = { [unowned self, unowned app, unowned owner] in
            guard let d = app.text.day(field.text) else {
                MessageForm(app.forms, owner: self, title: title, text: "Invalid Date specified.")
                return
            }
            owner.go(to: d)
            hide()
        }
        add(FormButton(PixelRect(x: 40, y: 60, width: 92, height: 25), "Go To", action: go))
        add(FormButton(PixelRect(x: 168, y: 60, width: 92, height: 25), "Cancel") { [unowned self] in hide() })
        field.onReturn = go
        defaultAction = go
        cancelAction = { [unowned self] in hide() }
        show()
        focus(on: field)
    }
}
