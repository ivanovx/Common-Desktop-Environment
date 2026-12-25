import CCairo
import CX11
import MotifGraphics
import MotifX11

/// Position/size readout shown during interactive move and resize.
///
/// It is redrawn for every applied pointer step, so it keeps one raster
/// buffer for its lifetime, skips repaints when the text did not change and
/// uploads the finished image in a single XPutImage (no flicker, no XRender).
final class FeedbackWindow {
    private let display: OpaquePointer
    private let root: Window
    private let visual: UnsafeMutablePointer<Visual>
    private let blitter: XImageBlitter
    private let raster = RasterSurface()
    private var window: Window = 0
    private var mapped = false
    private var position: (x: Int, y: Int)?
    private var shownText: (String, String)?
    private let width = 170
    private let height = 46

    init(display: OpaquePointer, root: Window, visual: UnsafeMutablePointer<Visual>, blitter: XImageBlitter) {
        self.display = display
        self.root = root
        self.visual = visual
        self.blitter = blitter
    }

    deinit { close() }

    func show(x: Int, y: Int, width: Int, height: Int, screenWidth: Int, screenHeight: Int) {
        let positionX = max(8, min(x, screenWidth - self.width - 8))
        let positionY = max(8, min(y, screenHeight - self.height - 8))
        if window == 0 {
            var attributes = XSetWindowAttributes()
            attributes.override_redirect = 1
            attributes.background_pixel = blitter.pixel(
                red: 0.88, green: 0.89, blue: 0.90, colormap: XDefaultColormap(display, XDefaultScreen(display))
            )
            window = XCreateWindow(
                display, root, Int32(positionX), Int32(positionY), UInt32(self.width), UInt32(self.height),
                0, 0, X11WindowClass.inputOutput, visual,
                (1 << 9) | (1 << 1), // CWOverrideRedirect | CWBackPixel
                &attributes
            )
            position = (positionX, positionY)
        } else if position?.x != positionX || position?.y != positionY {
            XMoveWindow(display, window, Int32(positionX), Int32(positionY))
            position = (positionX, positionY)
        }
        guard window != 0 else { return }
        if !mapped {
            XMapRaised(display, window)
            mapped = true
            shownText = nil
        }
        render(position: "\(x),\(y)", size: "\(width)x\(height)")
    }

    func hide() {
        guard window != 0, mapped else { return }
        XUnmapWindow(display, window)
        mapped = false
    }

    func close() {
        guard window != 0 else { return }
        XDestroyWindow(display, window)
        window = 0
        mapped = false
    }

    private func render(position: String, size: String) {
        if let shownText, shownText == (position, size) { return }
        shownText = (position, size)
        guard raster.prepare(width: width, height: height) else { return }
        let width = Double(self.width)
        let height = Double(self.height)
        raster.draw { context in
            cairo_set_source_rgb(context, 0.88, 0.89, 0.90)
            cairo_paint(context)
            cairo_set_line_width(context, 1)
            cairo_set_source_rgb(context, 0.99, 0.99, 0.99)
            cairo_move_to(context, 1, height - 1)
            cairo_line_to(context, 1, 1)
            cairo_line_to(context, width - 1, 1)
            cairo_stroke(context)
            cairo_set_source_rgb(context, 0.35, 0.38, 0.41)
            cairo_move_to(context, width - 1, 1)
            cairo_line_to(context, width - 1, height - 1)
            cairo_line_to(context, 1, height - 1)
            cairo_stroke(context)
            CairoFonts.select(context, "Monospace", bold: true)
            cairo_set_font_size(context, 12)
            cairo_set_source_rgb(context, 0.14, 0.15, 0.16)
            position.withCString {
                cairo_move_to(context, 12, 19)
                cairo_show_text(context, $0)
            }
            size.withCString {
                cairo_move_to(context, 92, 19)
                cairo_show_text(context, $0)
            }
            cairo_set_source_rgb(context, 0.30, 0.32, 0.34)
            "position               size".withCString {
                cairo_move_to(context, 12, 36)
                cairo_show_text(context, $0)
            }
        }
        blitter.put(raster, to: window)
    }
}
