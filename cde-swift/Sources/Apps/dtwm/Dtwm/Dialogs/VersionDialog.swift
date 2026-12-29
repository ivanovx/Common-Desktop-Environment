import CCairo
import CDEGeometry
import CDEVersion
import CX11
import MotifControls
import MotifGraphics
import MotifTheme
import MotifX11

/// f.version: "About dtwm".
final class VersionDialog {
    private let width = 460
    private let height = 292
    private let blitter: XImageBlitter
    private let root: Window
    private let router: XEventRouter
    private var surface: ControlWindow?

    init(blitter: XImageBlitter, root: Window, router: XEventRouter) {
        self.blitter = blitter
        self.root = root
        self.router = router
    }

    deinit { close() }

    var window: Window { surface?.window ?? 0 }

    private var closeButton: PixelRect { PixelRect(x: width - 92, y: height - 36, width: 76, height: 25) }

    func show(screenWidth: Int, screenHeight: Int) {
        if surface == nil {
            let created = ControlWindow(
                blitter: blitter, parent: root, width: width, height: height,
                eventMask: XEventMask.buttonPress, router: router
            )
            guard created.isAlive else { return }
            created.paint = { [unowned self] context in paint(context) }
            surface = created
        }
        surface?.move(x: max(8, (screenWidth - width) / 2), y: max(8, (screenHeight - height) / 2))
        surface?.show()
        surface?.commit()
    }

    func render() { surface?.redraw() }

    private func paint(_ context: OpaquePointer) {
        Controls.dialogChrome(context, width: width, height: height, titleHeight: 30, title: "About dtwm")
        let style = ControlStyle.standard
        CairoDrawing.fill(context, PixelRect(x: 18, y: 50, width: 38, height: 38),
                          .init(red: 0.18, green: 0.25, blue: 0.32))
        CairoDrawing.fill(context, PixelRect(x: 22, y: 54, width: 30, height: 30),
                          .init(red: 0.91, green: 0.93, blue: 0.95))
        Controls.label(context, "dtwm", x: 66, y: 66, size: 15, bold: true,
                       color: .init(red: 0.20, green: 0.31, blue: 0.42), style: style)
        Controls.label(context, CDEVersion.title, x: 66, y: 84, size: 11,
                       color: .init(red: 0.18, green: 0.19, blue: 0.20), style: style)
        Controls.label(context, CDEVersion.author, x: 66, y: 101, size: 10,
                       color: .init(red: 0.35, green: 0.36, blue: 0.38), style: style)
        let gray = RGBColor(red: 0.35, green: 0.36, blue: 0.38)
        Controls.label(context, CDEVersion.copyright, x: 66, y: 117, size: 10, color: gray, style: style)
        Controls.label(context, CDECredits.title, x: 18, y: 146, size: 11, bold: true, style: style)
        var y = 163.0
        for paragraph in [CDECredits.creators, CDECredits.openSource] {
            for line in TextLayout.wrap(paragraph, width: width - 36, size: 10, lines: 4) {
                Controls.label(context, line, x: 18, y: y, size: 10, color: gray, style: style)
                y += 14
            }
            y += 4
        }
        Controls.pushButton(context, closeButton, label: "Close", style: style)
    }

    func handleButton(x: Int, y: Int) -> Bool {
        guard surface != nil else { return false }
        if y >= height - 46 { close() }
        return true
    }

    func close() {
        surface?.destroy()
        surface = nil
    }
}
