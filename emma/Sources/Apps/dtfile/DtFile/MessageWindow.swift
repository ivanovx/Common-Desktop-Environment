import CCairo
import EDSGeometry
import CX11
import DtFileCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifTheme
import MotifX11

/// A message, or a question with a confirming button and Cancel.
final class MessageWindow: ToolWindow {
    let title: [String]
    let text: [String]
    private let isQuestion: Bool
    let action: () -> Void

    init(context: AppContext, title: String, text: String, confirm: String?, action: @escaping () -> Void) {
        let width = 420
        self.title = Self.wrap(title, width: width - 90, size: 13, bold: true)
        self.text = Self.wrap(text, width: width - 90, size: 12)
        self.action = action
        isQuestion = confirm != nil
        let height = 30 + self.title.count * 19 + self.text.count * 17 + 52
        super.init(context: context, title: "File Manager", width: width, height: max(120, height))
        let y = surface.height - 37
        let accept = { [unowned self] in
            close()
            action()
        }
        if let confirm {
            buttons = [PushButton(label: confirm, rect: PixelRect(x: width - 240, y: y, width: 120, height: 25),
                                  action: accept),
                       PushButton(label: "Cancel", rect: PixelRect(x: width - 110, y: y, width: 96, height: 25),
                                  action: { [unowned self] in close() })]
        } else {
            buttons = [PushButton(label: "OK", rect: PixelRect(x: width - 110, y: y, width: 96, height: 25),
                                  action: accept)]
        }
        context.iconsChanged.append { [weak self] in self?.surface.redraw() }
    }

    override func paint(_ cairo: OpaquePointer) {
        if let icon = context.icon(isQuestion ? "dialog-question|dialog-warning" : "dialog-information|dialog-warning",
                                   size: 40) {
            cairo_set_source_surface(cairo, icon, 18, 18)
            cairo_paint(cairo)
        }
        var y = 32.0
        for line in title {
            Controls.label(cairo, line, x: 74, y: y, size: 13, bold: true)
            y += 19
        }
        y += 2
        for line in text {
            Controls.label(cairo, line, x: 74, y: y, size: 12)
            y += 17
        }
    }

    override func key(_ key: KeyStroke) {
        if key.symbol == XKey.enter { buttons.first?.action() } else { super.key(key) }
    }
}
