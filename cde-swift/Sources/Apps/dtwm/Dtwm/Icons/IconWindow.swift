import CCairo
import CX11
import MotifControls
import MotifGraphics
import MotifX11
import Foundation

final class IconWindow {
    private(set) var window: Window
    private let display: OpaquePointer
    private let visual: UnsafeMutablePointer<Visual>
    private let blitter: XImageBlitter
    private(set) var title: String
    private let iconPixmap: Pixmap
    private let iconMask: Pixmap
    private let imageMinimum: (width: Int, height: Int)
    private let imageMaximum: (width: Int, height: Int)
    private let imageForeground: String?
    private let imageBackground: String?
    private let imageTopShadow: String?
    private let imageBottomShadow: String?

    init(
        display: OpaquePointer,
        blitter: XImageBlitter,
        root: Window,
        visual: UnsafeMutablePointer<Visual>,
        title: String,
        x: Int,
        y: Int,
        iconPixmap: Pixmap = 0,
        iconMask: Pixmap = 0,
        imageMinimum: (width: Int, height: Int) = (16, 16),
        imageMaximum: (width: Int, height: Int) = (50, 50),
        imageForeground: String? = nil,
        imageBackground: String? = nil,
        imageTopShadow: String? = nil,
        imageBottomShadow: String? = nil
    ) {
        self.display = display
        self.visual = visual
        self.blitter = blitter
        self.title = title
        self.iconPixmap = iconPixmap
        self.iconMask = iconMask
        self.imageMinimum = imageMinimum
        self.imageMaximum = imageMaximum
        self.imageForeground = imageForeground
        self.imageBackground = imageBackground
        self.imageTopShadow = imageTopShadow
        self.imageBottomShadow = imageBottomShadow
        var attributes = XSetWindowAttributes()
        attributes.override_redirect = 1
        window = XCreateWindow(
            display,
            root,
            Int32(x),
            Int32(y),
            72,
            74,
            0,
            0,
            X11WindowClass.inputOutput,
            visual,
            1 << 9,
            &attributes
        )
        guard window != 0 else { return }
        XSelectInput(display, window, 1 << 2 | 1 << 3 | 1 << 6 | 1 << 15)
    }

    func update(title: String) {
        self.title = title
        render(active: false)
    }

    func render(active: Bool) {
        guard window != 0 else { return }
        guard let drawing = OffscreenDrawing(blitter: blitter, drawable: window, width: 72, height: 74
        ) else { return }
        let surface = drawing.surface
        let context = drawing.context

        cairo_set_source_rgb(context, active ? 0.36 : 0.82, active ? 0.47 : 0.83, active ? 0.60 : 0.84)
        cairo_rectangle(context, 0, 0, 72, 74)
        cairo_fill(context)
        cairo_set_source_rgb(context, 0.98, 0.98, 0.98)
        cairo_move_to(context, 1, 73)
        cairo_line_to(context, 1, 1)
        cairo_line_to(context, 71, 1)
        cairo_set_line_width(context, 2)
        cairo_stroke(context)
        cairo_set_source_rgb(context, 0.34, 0.36, 0.38)
        cairo_move_to(context, 71, 1)
        cairo_line_to(context, 71, 73)
        cairo_line_to(context, 1, 73)
        cairo_stroke(context)

        if iconPixmap == 0 {
            cairo_set_source_rgb(context, 0.88, 0.89, 0.90)
            cairo_rectangle(context, 12, 8, 48, 44)
            cairo_fill(context)
            cairo_set_source_rgb(context, 0.37, 0.43, 0.49)
            cairo_rectangle(context, 18, 15, 36, 28)
            cairo_stroke(context)
            cairo_move_to(context, 18, 21)
            cairo_line_to(context, 54, 21)
            cairo_stroke(context)
        } else {
            setColor(context, imageBackground, fallback: (0.88, 0.89, 0.90))
            cairo_rectangle(context, 12, 8, 48, 44)
            cairo_fill(context)
            setColor(context, imageTopShadow, fallback: (0.98, 0.98, 0.98))
            cairo_move_to(context, 12, 51)
            cairo_line_to(context, 12, 8)
            cairo_line_to(context, 59, 8)
            cairo_stroke(context)
            setColor(context, imageBottomShadow, fallback: (0.34, 0.36, 0.38))
            cairo_move_to(context, 60, 8)
            cairo_line_to(context, 60, 51)
            cairo_line_to(context, 12, 51)
            cairo_stroke(context)
        }

        CairoFonts.select(context, "Sans", bold: false)
        cairo_set_font_size(context, 9)
        var extents = cairo_text_extents_t()
        title.withCString { cairo_text_extents(context, $0, &extents) }
        cairo_save(context)
        cairo_rectangle(context, 5, 54, 62, 16)
        cairo_clip(context)
        cairo_set_source_rgb(context, 0.04, 0.04, 0.08)
        title.withCString {
            cairo_move_to(context, max(5, 36 - extents.width / 2), 67)
            cairo_show_text(context, $0)
        }
        cairo_restore(context)
        drawing.present()
        drawIconPixmap()
        cairo_surface_mark_dirty(surface)
    }

    func show() {
        guard window != 0 else { return }
        XMapRaised(display, window)
        render(active: false)
    }

    func hide() {
        guard window != 0 else { return }
        XUnmapWindow(display, window)
    }

    func close() {
        guard window != 0 else { return }
        XDestroyWindow(display, window)
        window = 0
    }

    private func drawIconPixmap() {
        guard iconPixmap != 0 else { return }
        var root: Window = 0
        var x: Int32 = 0
        var y: Int32 = 0
        var width: UInt32 = 0
        var height: UInt32 = 0
        var border: UInt32 = 0
        var depth: UInt32 = 0
        guard XGetGeometry(
            display,
            iconPixmap,
            &root,
            &x,
            &y,
            &width,
            &height,
            &border,
            &depth
        ) != 0, let gc = XCreateGC(display, window, 0, nil) else { return }
        defer { XFreeGC(display, gc) }
        guard Int(width) >= imageMinimum.width, Int(height) >= imageMinimum.height else { return }
        let sourceWidth = min(width, UInt32(min(48, imageMaximum.width)))
        let sourceHeight = min(height, UInt32(min(44, imageMaximum.height)))
        let sourceX = Int32((width - sourceWidth) / 2)
        let sourceY = Int32((height - sourceHeight) / 2)
        let destinationX = Int32(36 - Int(sourceWidth) / 2)
        let destinationY = Int32(30 - Int(sourceHeight) / 2)
        if iconMask != 0 {
            XSetClipMask(display, gc, iconMask)
            XSetClipOrigin(display, gc, destinationX - sourceX, destinationY - sourceY)
        }
        if depth == 1 {
            var attributes = XWindowAttributes()
            guard XGetWindowAttributes(display, window, &attributes) != 0,
                  let screen = attributes.screen else { return }
            let colormap = XDefaultColormapOfScreen(screen)
            let foreground = resolvePixel(
                imageForeground, fallback: XBlackPixelOfScreen(screen), colormap: colormap
            )
            let background = resolvePixel(
                imageBackground, fallback: XWhitePixelOfScreen(screen), colormap: colormap
            )
            defer {
                if foreground.allocated {
                    var pixel = foreground.pixel
                    XFreeColors(display, colormap, &pixel, 1, 0)
                }
                if background.allocated {
                    var pixel = background.pixel
                    XFreeColors(display, colormap, &pixel, 1, 0)
                }
            }
            XSetForeground(display, gc, foreground.pixel)
            XSetBackground(display, gc, background.pixel)
            XCopyPlane(display, iconPixmap, window, gc, sourceX, sourceY,
                       sourceWidth, sourceHeight, destinationX, destinationY, 1)
        } else {
            var attributes = XWindowAttributes()
            guard XGetWindowAttributes(display, window, &attributes) != 0 else { return }
            guard depth == UInt32(attributes.depth) else {
                FileHandle.standardError.write(Data("dtwm: unsupported icon pixmap depth \(depth)\n".utf8))
                return
            }
            XCopyArea(display, iconPixmap, window, gc, sourceX, sourceY,
                      sourceWidth, sourceHeight, destinationX, destinationY)
        }
    }

    private func resolvePixel(
        _ name: String?,
        fallback: UInt,
        colormap: Colormap
    ) -> (pixel: UInt, allocated: Bool) {
        guard let name, !name.isEmpty else { return (fallback, false) }
        var color = XColor()
        guard name.withCString({ XParseColor(display, colormap, $0, &color) }) != 0,
              XAllocColor(display, colormap, &color) != 0 else { return (fallback, false) }
        return (color.pixel, true)
    }

    private func setColor(
        _ context: OpaquePointer,
        _ name: String?,
        fallback: (red: Double, green: Double, blue: Double)
    ) {
        guard let name, !name.isEmpty else {
            cairo_set_source_rgb(context, fallback.red, fallback.green, fallback.blue)
            return
        }
        var attributes = XWindowAttributes()
        guard XGetWindowAttributes(display, window, &attributes) != 0,
              let screen = attributes.screen else {
            cairo_set_source_rgb(context, fallback.red, fallback.green, fallback.blue)
            return
        }
        let colormap = XDefaultColormapOfScreen(screen)
        var color = XColor()
        guard name.withCString({ XParseColor(display, colormap, $0, &color) }) != 0 else {
            cairo_set_source_rgb(context, fallback.red, fallback.green, fallback.blue)
            return
        }
        cairo_set_source_rgb(
            context,
            Double(color.red) / Double(UInt16.max),
            Double(color.green) / Double(UInt16.max),
            Double(color.blue) / Double(UInt16.max)
        )
    }
}
