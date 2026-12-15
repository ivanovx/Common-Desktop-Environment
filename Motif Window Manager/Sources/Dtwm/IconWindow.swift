import CCairo
import CX11
import Foundation

final class IconWindow {
    let window: Window
    private let display: OpaquePointer
    private let visual: UnsafeMutablePointer<Visual>
    private(set) var title: String
    private let iconPixmap: Pixmap
    private let iconMask: Pixmap

    init(
        display: OpaquePointer,
        root: Window,
        visual: UnsafeMutablePointer<Visual>,
        title: String,
        x: Int,
        y: Int,
        iconPixmap: Pixmap = 0,
        iconMask: Pixmap = 0
    ) {
        self.display = display
        self.visual = visual
        self.title = title
        self.iconPixmap = iconPixmap
        self.iconMask = iconMask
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
            2,
            visual,
            1 << 9,
            &attributes
        )
        XSelectInput(display, window, 1 << 2 | 1 << 3 | 1 << 6 | 1 << 15)
    }

    func update(title: String) {
        self.title = title
        render(active: false)
    }

    func render(active: Bool) {
        guard let surface = cairo_xlib_surface_create(display, window, visual, 72, 74),
              cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS,
              let context = cairo_create(surface) else { return }
        defer {
            cairo_destroy(context)
            cairo_surface_destroy(surface)
        }

        cairo_set_source_rgb(context, active ? 0.42 : 0.55, active ? 0.40 : 0.55, active ? 0.68 : 0.64)
        cairo_rectangle(context, 0, 0, 72, 74)
        cairo_fill(context)
        cairo_set_source_rgb(context, 0.96, 0.96, 1)
        cairo_move_to(context, 1, 73)
        cairo_line_to(context, 1, 1)
        cairo_line_to(context, 71, 1)
        cairo_set_line_width(context, 2)
        cairo_stroke(context)
        cairo_set_source_rgb(context, 0.18, 0.18, 0.27)
        cairo_move_to(context, 71, 1)
        cairo_line_to(context, 71, 73)
        cairo_line_to(context, 1, 73)
        cairo_stroke(context)

        cairo_set_source_rgb(context, 0.83, 0.85, 0.94)
        cairo_rectangle(context, 12, 8, 48, 44)
        cairo_fill(context)
        cairo_set_source_rgb(context, 0.25, 0.28, 0.56)
        cairo_rectangle(context, 18, 15, 36, 28)
        cairo_stroke(context)
        cairo_set_source_rgb(context, 0.25, 0.28, 0.56)
        cairo_move_to(context, 18, 21)
        cairo_line_to(context, 54, 21)
        cairo_stroke(context)

        cairo_select_font_face(context, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_NORMAL)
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
        cairo_surface_flush(surface)
        drawIconPixmap()
        cairo_surface_mark_dirty(surface)
    }

    func show() {
        XMapRaised(display, window)
        render(active: false)
    }

    func hide() { XUnmapWindow(display, window) }

    func close() { XDestroyWindow(display, window) }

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
        let sourceWidth = min(width, 48)
        let sourceHeight = min(height, 44)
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
            XSetForeground(display, gc, XBlackPixelOfScreen(screen))
            XSetBackground(display, gc, XWhitePixelOfScreen(screen))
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
}
