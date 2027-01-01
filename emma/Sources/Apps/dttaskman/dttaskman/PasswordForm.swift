import EDSGeometry
import CX11
import MotifControls
import MotifGraphics

/// Asks for the password before something is done as root.
final class PasswordForm: FormWindow {
    private static let width = 420

    /// The answer is nil when the user cancels.
    @discardableResult
    init(_ context: FormContext, owner: FormWindow, text: String, button: String, answer: @escaping (String?) -> Void) {
        let lines = TextLayout.wrap(text, width: Self.width - 32, size: 12, lines: 6), below = 16 + lines.count * 17 + 8
        super.init(context, title: "Password Needed", width: Self.width, height: below + 84, owner: owner, modal: true)
        for (index, line) in lines.enumerated() {
            add(FormLabel(PixelRect(x: 16, y: 16 + index * 17, width: Self.width - 28, height: 17), line))
        }
        add(FormLabel(PixelRect(x: 16, y: below + 5, width: 80, height: 17), "Password:", bold: true))
        let field = add(FormField(PixelRect(x: 100, y: below, width: Self.width - 116, height: 26), isSecret: true))
        // Keeps the window alive until the answer.
        let finish = { [self] (isConfirmed: Bool) in
            guard isShown else { return }
            let password = field.text
            field.text = ""
            hide()
            (defaultAction, cancelAction, finished) = ({}, {}, { _ in })
            surface.destroy()
            answer(isConfirmed ? password : nil)
        }
        finished = finish
        defaultAction = { finish(true) }
        cancelAction = { finish(false) }
        for (index, label) in [button, "Cancel"].enumerated() {
            add(FormButton(PixelRect(x: Self.width - 16 - (2 - index) * 110 + 10, y: below + 42, width: 100, height: 26), label) { [weak self] in
                self?.finished(index == 0)
            })
        }
        let place = owner.position
        self.place(x: place.x + (owner.surface.width - Self.width) / 2, y: place.y + (owner.surface.height - surface.height) / 2)
        show()
    }

    private var finished: (Bool) -> Void = { _ in }
}
