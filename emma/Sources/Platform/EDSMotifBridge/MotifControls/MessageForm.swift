import EDSGeometry
import Foundation
import MotifGraphics

/// A message or a question over another window, which waits for the answer
/// (XmMessageBox).
public final class MessageForm: FormWindow {
    private static let margin = 16, minimumWidth = 360, buttonWidth = 92

    /// The answer is the number of the button; Escape and Close give the
    /// last one. The message keeps itself alive until then.
    @discardableResult
    public init(_ context: FormContext, owner: FormWindow?, title: String, text: String, buttons: [String] = ["OK"],
                answer: @escaping (Int) -> Void = { _ in }) {
        let buttonsWidth = buttons.count * (Self.buttonWidth + 10) + 2 * Self.margin
        let width = max(Self.minimumWidth, buttonsWidth), textWidth = width - 2 * Self.margin
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .flatMap { TextLayout.wrap(String($0), width: textWidth, size: 12, lines: 12) }
        let height = Self.margin + lines.count * 17 + 16 + 25 + Self.margin
        super.init(context, title: title, width: width, height: height, owner: owner, modal: true)
        for (index, line) in lines.enumerated() {
            add(FormLabel(PixelRect(x: Self.margin, y: Self.margin + index * 17, width: textWidth + 4, height: 17), line))
        }
        let finish = { [self] (index: Int) in // Keeps the message alive.
            guard isShown else { return }
            hide()
            (defaultAction, cancelAction, answered) = ({}, {}, { _ in })
            surface.destroy()
            answer(index)
        }
        let left = (width - buttons.count * Self.buttonWidth - (buttons.count - 1) * 10) / 2
        for (index, label) in buttons.enumerated() {
            add(FormButton(PixelRect(x: left + index * (Self.buttonWidth + 10), y: height - Self.margin - 25,
                                     width: Self.buttonWidth, height: 25), label) { [weak self] in self?.answered(index) })
        }
        answered = finish
        defaultAction = { finish(0) }
        cancelAction = { finish(buttons.count - 1) }
        if let owner, owner.isShown {
            let place = owner.position
            self.place(x: place.x + (owner.surface.width - width) / 2, y: place.y + (owner.surface.height - height) / 2)
        }
        show()
    }

    private var answered: (Int) -> Void = { _ in }
}
