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

/// A small top-level window with push buttons; the window manager frames it.
class ToolWindow: XEventTarget {
    struct PushButton {
        var label: String
        var rect: PixelRect
        var action: () -> Void
    }

    let context: AppContext
    let surface: ControlWindow
    var closed: () -> Void = {}
    var buttons: [PushButton] = []
    private var pressed: Int?

    init(context: AppContext, title: String, width: Int, height: Int, isDialog: Bool = true) {
        self.context = context
        // In the middle of the screen, a little above centre.
        let x = max(0, (context.screenWidth - width) / 2)
        let y = max(0, (context.screenHeight - height) * 2 / 5)
        surface = ControlWindow(
            blitter: context.blitter, parent: context.root, x: x, y: y, width: width, height: height,
            eventMask: XEventMask.buttonPress | XEventMask.buttonRelease | XEventMask.keyPress
                | XEventMask.structureNotify,
            overrideRedirect: false
        )
        let window = surface.window
        context.describe(window, title: title, instance: "dtfile", className: "Dtfile")
        context.properties.writeAtoms([context.atom("_NET_WM_WINDOW_TYPE_\(isDialog ? "DIALOG" : "NORMAL")")],
                                      to: window, property: context.atom("_NET_WM_WINDOW_TYPE"))
        var hints = XSizeHints()
        hints.flags = 1 << 2 | 1 << 3 // PPosition | PSize
        hints.x = Int32(DisplayScale.physical(x))
        hints.y = Int32(DisplayScale.physical(y))
        hints.width = Int32(DisplayScale.physical(width))
        hints.height = Int32(DisplayScale.physical(height))
        if isDialog {
            hints.flags |= 1 << 4 | 1 << 5 // PMinSize | PMaxSize
            hints.min_width = Int32(DisplayScale.physical(width))
            hints.max_width = Int32(DisplayScale.physical(width))
            hints.min_height = Int32(DisplayScale.physical(height))
            hints.max_height = Int32(DisplayScale.physical(height))
        }
        XSetWMNormalHints(context.display, window, &hints)
        context.router.register(window, self)
        surface.paint = { [unowned self] cairo in
            CairoDrawing.fill(cairo, PixelRect(x: 0, y: 0, width: surface.width, height: surface.height),
                              RGBColor(hex: 0xECE9D8))
            paint(cairo)
            for (index, button) in buttons.enumerated() {
                Controls.pushButton(cairo, button.rect, label: button.label, pressed: pressed == index)
            }
        }
    }

    func show() {
        surface.show()
        surface.commit()
    }

    func raise() { XMapRaised(context.display, surface.window) }

    func close() {
        guard surface.isAlive else { return }
        context.router.unregister(surface.window)
        // Withdrawn first, so the window manager takes its frame away in order.
        XWithdrawWindow(context.display, surface.window, context.screen)
        surface.destroy()
        // The caller may be a method of this very object.
        let closed = closed
        context.after(0) { closed() }
    }

    // For subclasses.
    func paint(_ cairo: OpaquePointer) {}
    func clicked(x: Int, y: Int, button: UInt32) {}
    func key(_ key: KeyStroke) { if key.symbol == XKey.escape { close() } }
    func resized() {}

    func handle(_ event: inout XEvent) -> Bool {
        switch event.type {
        case XEventKind.expose:
            return surface.handle(&event)
        case XEventKind.configureNotify:
            let width = Int(event.xconfigure.width), height = Int(event.xconfigure.height)
            guard width != surface.width || height != surface.height else { break }
            surface.sizeChanged(width: width, height: height)
            resized()
            surface.commit()
        case XEventKind.buttonPress:
            let x = Int(event.xbutton.x), y = Int(event.xbutton.y)
            pressed = event.xbutton.button == 1 ? buttons.firstIndex { $0.rect.contains(x: x, y: y) } : nil
            if pressed != nil { surface.redraw() } else { clicked(x: x, y: y, button: event.xbutton.button) }
        case XEventKind.buttonRelease:
            guard let index = pressed else { break }
            pressed = nil
            surface.redraw()
            if buttons.indices.contains(index),
               buttons[index].rect.contains(x: Int(event.xbutton.x), y: Int(event.xbutton.y)) {
                buttons[index].action()
            }
        case XEventKind.keyPress:
            key(KeyStroke(&event))
        case XEventKind.clientMessage where context.isDeleteRequest(event):
            close()
        default:
            return false
        }
        return true
    }

    static func wrap(_ text: String, width: Int, size: Double, bold: Bool = false) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .flatMap { TextLayout.wrap(String($0), width: width, size: size, bold: bold, lines: 4) }
    }
}
