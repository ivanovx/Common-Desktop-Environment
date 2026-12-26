import CCairo
import CX11
import DtHelloCore
import Foundation
import MotifControls
import MotifGraphics
import MotifTheme
import MotifX11

/// The window over the whole screen, and the small one by which the program
/// notices that the window manager runs.
final class HelloScreen {
    private let display: OpaquePointer, root: Window
    private let surface: ControlWindow, probe: Window

    init(display: OpaquePointer, lines: [String], metrics: HelloMetrics, background: RGBColor, foreground: RGBColor) {
        self.display = display
        let screen = XDefaultScreen(display)
        root = XRootWindow(display, screen)
        let blitter = XImageBlitter(display: display, root: root, visual: XDefaultVisual(display, screen), depth: XDefaultDepth(display, screen))
        let width = DisplayScale.screenWidth(display, screen), height = DisplayScale.screenHeight(display, screen)
        surface = ControlWindow(blitter: blitter, parent: root, width: width, height: height, eventMask: 0, name: "dthello")
        let hourglass = XCreateFontCursor(display, 150) // XC_watch
        XDefineCursor(display, surface.window, hourglass)

        // Wanted by every window manager: a normal window without frame.
        probe = XCreateSimpleWindow(display, root, 0, 0, 1, 1, 0, 0, 0)
        XStoreName(display, probe, "dthello")
        XSelectInput(display, probe, XEventMask.structureNotify)
        let hints = XInternAtom(display, "_MOTIF_WM_HINTS", 0)
        // MWM_HINTS_FUNCTIONS | MWM_HINTS_DECORATIONS, and none of both.
        XProperties(display: display, utf8String: 0).writeLongs([3, 0, 0, 0, 0], to: probe, property: hints, type: hints)

        surface.paint = { cairo in
            CairoDrawing.fill(cairo, PixelRect(x: 0, y: 0, width: width, height: height), background)
            CairoDrawing.setSource(cairo, foreground)
            let lineHeight = metrics.fontSize * 1.35
            let widest = lines.map { TextLayout.width($0, size: metrics.fontSize) }.max() ?? 0
            let fits = Int(widest) + metrics.offset + metrics.box <= width
            if fits {
                let box = metrics.box
                for side in [PixelRect(x: 0, y: 0, width: width, height: box), PixelRect(x: 0, y: height - box, width: width, height: box),
                             PixelRect(x: 0, y: 0, width: box, height: height), PixelRect(x: width - box, y: 0, width: box, height: height)] {
                    CairoDrawing.fill(cairo, side, foreground)
                }
            }
            let x = fits ? Double(metrics.offset + metrics.box) : 0
            var y = (Double(height) - Double(lines.count) * lineHeight) / 2 + metrics.fontSize
            for line in lines {
                Controls.label(cairo, line, x: x, y: y.rounded(), size: metrics.fontSize, color: foreground)
                y += lineHeight
            }
        }
    }

    /// Returns when the window manager has taken the small window, or at
    /// the end of the time.
    func wait(seconds: Int) {
        surface.show()
        surface.redraw()
        XMapWindow(display, probe)
        let end = Date().addingTimeInterval(Double(seconds))
        while true {
            while XPending(display) > 0 {
                var event = XEvent()
                XNextEvent(display, &event)
                if event.xany.window == probe {
                    if event.type == XEventKind.reparentNotify, event.xreparent.parent != root { return }
                } else {
                    _ = surface.handle(&event)
                }
            }
            let rest = end.timeIntervalSinceNow
            guard rest > 0 else { return }
            var descriptor = pollfd(fd: XConnectionNumber(display), events: Int16(POLLIN), revents: 0)
            _ = poll(&descriptor, 1, Int32(min(rest * 1000 + 1, 60_000)))
            if descriptor.revents & Int16(POLLHUP | POLLERR) != 0 { return }
        }
    }
}
