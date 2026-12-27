import CDEGeometry
import DtStyleCore
import MotifControls
import MotifGraphics

/// Around the content of a dialog.
let margin = 14

/// A dialog of the Style Manager with OK, Default and Cancel at the bottom.
class StyleDialog: FormWindow {
    let app: StyleApp

    /// `height` is that of the content, without the buttons.
    init(_ app: StyleApp, _ component: StyleComponent, width: Int, height: Int, hasDefault: Bool = false) {
        self.app = app
        super.init(app.forms, title: "Style Manager - \(component.title)", width: width, height: height + 50)
        var buttons: [(String, () -> Void)] = [("OK", { [unowned self] in accept() })]
        if hasDefault { buttons.append(("Default", { [unowned self] in restoreDefaults() })) }
        buttons.append(("Cancel", { [unowned self] in cancel() }))
        let each = 92, gap = 12, left = (width - buttons.count * each - (buttons.count - 1) * gap) / 2
        footer = buttons.enumerated().map { index, button in
            FormButton(PixelRect(x: left + index * (each + gap), y: height + 12, width: each, height: 25), button.0, action: button.1)
        }
        defaultAction = { [unowned self] in accept() }
        cancelAction = { [unowned self] in cancel() }
    }

    private var footer: [FormButton] = []
    private var isPlaced = false

    // MARK: for the dialogs

    /// Takes the present settings into the controls.
    func load() {}
    /// Makes the changes last. False keeps the dialog open.
    func apply() -> Bool { true }
    /// Takes back what was changed while the dialog was open.
    func restore() {}
    /// The Default button.
    func restoreDefaults() {}

    // MARK: showing

    override func show() {
        guard !isShown else { return super.show() }
        // The buttons come last for Tab.
        footer.forEach { add($0) }
        footer = []
        if !isPlaced, let main = app.main {
            isPlaced = true
            let place = main.position
            self.place(x: place.x + (main.surface.width - surface.width) / 2, y: place.y + main.surface.height + 40)
        }
        load()
        super.show()
    }

    override func hide() {
        super.hide()
        app.openDialogsChanged()
    }

    private func accept() { if apply() { hide() } }
    private func cancel() {
        restore()
        hide()
    }

    func inform(_ text: String, title: String = "Notice") { MessageForm(app.forms, owner: isShown ? self : app.main, title: title, text: text) }
}
