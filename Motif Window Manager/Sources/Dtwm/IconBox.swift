import CCairo
import CX11

final class IconBox {
    struct Entry {
        let client: Window
        let title: String
        let pixmap: Pixmap
        let mask: Pixmap
    }

    let window: Window
    private let display: OpaquePointer
    private let visual: UnsafeMutablePointer<Visual>
    private let cellWidth = 112
    private let cellHeight = 76
    private let columns = 3
    private let width = 352
    private let titleHeight = 28
    private var entries: [Entry] = []

    init(display: OpaquePointer, root: Window, visual: UnsafeMutablePointer<Visual>, screen: Int32, workspace: Int) {
        self.display = display
        self.visual = visual
        var attributes = XSetWindowAttributes()
        attributes.override_redirect = 1
        window = XCreateWindow(
            display,
            root,
            24,
            Int32(XDisplayHeight(display, screen) - 290),
            UInt32(width),
            272,
            0,
            0,
            2,
            visual,
            1 << 9,
            &attributes
        )
        XSelectInput(display, window, 1 << 2 | 1 << 15 | 1 << 17)
        XStoreName(display, window, "Icons - Workspace \(workspace + 1)")
    }

    func add(client: Window, title: String, pixmap: Pixmap, mask: Pixmap = 0) {
        if let index = entries.firstIndex(where: { $0.client == client }) {
            entries[index] = Entry(client: client, title: title, pixmap: pixmap, mask: mask)
        } else {
            entries.append(Entry(client: client, title: title, pixmap: pixmap, mask: mask))
        }
        render()
    }

    func remove(client: Window) {
        entries.removeAll { $0.client == client }
        render()
    }

    func client(at pointY: Int, x: Int) -> Window? {
        guard pointY >= titleHeight, x >= 0, x < width else { return nil }
        let row = (pointY - titleHeight) / cellHeight
        let column = min(columns - 1, x / cellWidth)
        let index = row * columns + column
        guard entries.indices.contains(index) else { return nil }
        return entries[index].client
    }

    func show() {
        XMapRaised(display, window)
        render()
    }

    func hide() { XUnmapWindow(display, window) }

    func close() { XDestroyWindow(display, window) }

    func render() {
        let rows = max(3, (entries.count + columns - 1) / columns)
        let height = titleHeight + rows * cellHeight
        XResizeWindow(display, window, UInt32(width), UInt32(height + 4))
        guard let surface = cairo_xlib_surface_create(
            display,
            window,
            visual,
            Int32(width),
            Int32(height + 4)
        ), cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS,
           let context = cairo_create(surface) else { return }
        defer {
            cairo_destroy(context)
            cairo_surface_destroy(surface)
        }

        cairo_set_source_rgb(context, 0.68, 0.69, 0.77)
        cairo_rectangle(context, 0, 0, Double(width), Double(height + 4))
        cairo_fill(context)
        cairo_set_source_rgb(context, 0.28, 0.3, 0.57)
        cairo_rectangle(context, 2, 2, Double(width - 4), Double(titleHeight - 2))
        cairo_fill(context)
        cairo_select_font_face(context, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
        cairo_set_font_size(context, 12)
        cairo_set_source_rgb(context, 1, 1, 1)
        "Icons".withCString {
            cairo_move_to(context, 10, 19)
            cairo_show_text(context, $0)
        }

        for (index, entry) in entries.enumerated() {
            let column = index % columns
            let row = index / columns
            let x = Double(4 + column * cellWidth)
            let y = Double(titleHeight + row * cellHeight)
            cairo_set_source_rgb(context, 0.81, 0.82, 0.88)
            cairo_rectangle(context, x + 2, y + 2, Double(cellWidth - 4), Double(cellHeight - 4))
            cairo_fill(context)
            cairo_set_source_rgb(context, 0.95, 0.95, 1)
            cairo_rectangle(context, x + 34, y + 7, 44, 38)
            cairo_fill(context)
            cairo_set_source_rgb(context, 0.24, 0.27, 0.52)
            cairo_rectangle(context, x + 41, y + 14, 30, 23)
            cairo_stroke(context)
            cairo_save(context)
            cairo_rectangle(context, x + 5, y + 52, Double(cellWidth - 10), 18)
            cairo_clip(context)
            cairo_select_font_face(context, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_NORMAL)
            cairo_set_font_size(context, 10)
            var extents = cairo_text_extents_t()
            entry.title.withCString { cairo_text_extents(context, $0, &extents) }
            cairo_set_source_rgb(context, 0.06, 0.06, 0.1)
            entry.title.withCString {
                cairo_move_to(context, x + Double(cellWidth) / 2 - extents.width / 2, y + 66)
                cairo_show_text(context, $0)
            }
            cairo_restore(context)
        }
        cairo_surface_flush(surface)
        for (index, entry) in entries.enumerated() {
            drawIcon(entry, index: index)
        }
        cairo_surface_mark_dirty(surface)
    }

    private func drawIcon(_ entry: Entry, index: Int) {
        guard entry.pixmap != 0 else { return }
        var sourceRoot: Window = 0
        var sourceX: Int32 = 0
        var sourceY: Int32 = 0
        var sourceWidth: UInt32 = 0
        var sourceHeight: UInt32 = 0
        var border: UInt32 = 0
        var depth: UInt32 = 0
        guard XGetGeometry(
            display, entry.pixmap, &sourceRoot, &sourceX, &sourceY,
            &sourceWidth, &sourceHeight, &border, &depth
        ) != 0, let gc = XCreateGC(display, window, 0, nil) else { return }
        defer { XFreeGC(display, gc) }

        let column = index % columns
        let row = index / columns
        let cellX = 4 + column * cellWidth
        let cellY = titleHeight + row * cellHeight
        let copyWidth = min(sourceWidth, 44)
        let copyHeight = min(sourceHeight, 38)
        let srcX = Int32((sourceWidth - copyWidth) / 2)
        let srcY = Int32((sourceHeight - copyHeight) / 2)
        let destX = Int32(cellX + 56 - Int(copyWidth) / 2)
        let destY = Int32(cellY + 26 - Int(copyHeight) / 2)
        if entry.mask != 0 {
            XSetClipMask(display, gc, entry.mask)
            XSetClipOrigin(display, gc, destX - srcX, destY - srcY)
        }
        if depth == 1 {
            var attributes = XWindowAttributes()
            guard XGetWindowAttributes(display, window, &attributes) != 0,
                  let screen = attributes.screen else { return }
            XSetForeground(display, gc, XBlackPixelOfScreen(screen))
            XSetBackground(display, gc, XWhitePixelOfScreen(screen))
            XCopyPlane(display, entry.pixmap, window, gc, srcX, srcY,
                       copyWidth, copyHeight, destX, destY, 1)
        } else {
            var attributes = XWindowAttributes()
            guard XGetWindowAttributes(display, window, &attributes) != 0,
                  depth == UInt32(attributes.depth) else { return }
            XCopyArea(display, entry.pixmap, window, gc, srcX, srcY,
                      copyWidth, copyHeight, destX, destY)
        }
    }
}
