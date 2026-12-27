import CDEGeometry
import Foundation
import MotifControls
import MotifGraphics

/// A dialog that lives until it is closed.
class PrintDialog: FormWindow {
    private var retained: PrintDialog?

    func open(over owner: FormWindow) {
        place(x: owner.position.x + 40, y: owner.position.y + 40)
        show()
        retained = self
    }

    func close() {
        hide()
        (defaultAction, cancelAction) = ({}, {})
        surface.destroy()
        retained = nil
    }

    /// Buttons in a row at the bottom.
    func buttons(_ items: [(String, () -> Void)]) {
        let width = 92, gap = (surface.width - items.count * width) / (items.count + 1)
        for (index, (label, action)) in items.enumerated() {
            add(FormButton(PixelRect(x: gap + index * (width + gap), y: surface.height - 40, width: width, height: 25), label, action: action))
        }
    }
}
