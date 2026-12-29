import CCairo
import CDEGeometry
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

    init(display: OpaquePointer, lines: [String], metrics: HelloMetrics, logo: VectorArtwork?, swift: OpaquePointer?, background: RGBColor, foreground: RGBColor) {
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
            if let logo {
                return Self.drawWelcome(cairo, lines, metrics, logo, swift, width: width, height: height, foreground)
            }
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

    /// The logo of the desktop, the message under it and what it is made with.
    private static func drawWelcome(_ cairo: OpaquePointer, _ lines: [String], _ metrics: HelloMetrics, _ logo: VectorArtwork,
                                    _ swift: OpaquePointer?, width: Int, height: Int, _ color: RGBColor) {
        let logoWidth = Double(width) * 0.55, logoHeight = logoWidth / logo.aspectRatio
        let top = Double(height) * 0.32
        logo.draw(cairo, x: ((Double(width) - logoWidth) / 2).rounded(), y: top.rounded(), height: logoHeight, color: color)
        func centered(_ text: String, y: Double, size: Double) {
            let x = (Double(width) - TextLayout.width(text, size: size)) / 2
            Controls.label(cairo, text, x: x.rounded(), y: y.rounded(), size: size, color: color)
        }
        let size = (metrics.fontSize * 0.62).rounded()
        var y = top + logoHeight + metrics.fontSize * 2.4
        for line in lines {
            centered(line, y: y, size: size)
            y += size * 1.5
        }
        let caption = "Written in Swift", icon = 28.0, bottom = Double(height) - 48
        guard let swift else { return centered(caption, y: bottom, size: size) }
        let left = ((Double(width) - icon - 10 - TextLayout.width(caption, size: size)) / 2).rounded()
        cairo_set_source_surface(cairo, swift, left, bottom - icon)
        cairo_paint(cairo)
        Controls.label(cairo, caption, x: left + icon + 10, y: (bottom - icon / 2 + size * 0.36).rounded(), size: size, color: color)
    }

    /// Returns when the window manager has taken the small window, or at
    /// the end of the time.
    func wait(seconds: Int) {
        surface.show()
        surface.redraw()
        XMapWindow(display, probe)
        var isWaiting = true
        let scheduler = TimerScheduler()
        scheduler.schedule("end", after: Double(seconds)) { isWaiting = false }
        X11EventLoop(display: display, scheduler: scheduler, mailbox: MainThreadMailbox()) { [self] event in
            if event.xany.window == probe {
                if event.type == XEventKind.reparentNotify, event.xreparent.parent != root { isWaiting = false }
            } else {
                _ = surface.handle(&event)
            }
        }
        .run(while: { isWaiting })
    }
}
