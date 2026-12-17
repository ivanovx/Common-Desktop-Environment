import CCairo
import CX11
import MotifControls
import MotifGraphics
import MotifX11

final class IconBox {
    struct Entry {
        let client: Window
        let title: String
        let pixmap: Pixmap
        let mask: Pixmap
        let minimumSize: (width: Int, height: Int)
        let maximumSize: (width: Int, height: Int)
        let foreground: String?
        let background: String?
    }

    private(set) var window: Window
    private let display: OpaquePointer
    private let visual: UnsafeMutablePointer<Visual>
    private let blitter: XImageBlitter
    private let cellWidth = 112
    private let cellHeight = 76
    private let columns = 3
    private let width = 352
    private let titleHeight = 28
    private let visibleRows = 3
    private let title: String
    private var firstVisibleRow = 0
    private var entries: [Entry] = []

    init(
        display: OpaquePointer,
        blitter: XImageBlitter,
        root: Window,
        visual: UnsafeMutablePointer<Visual>,
        screen: Int32,
        workspace: Int,
        title: String
    ) {
        self.display = display
        self.visual = visual
        self.blitter = blitter
        self.title = title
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
            X11WindowClass.inputOutput,
            visual,
            1 << 9,
            &attributes
        )
        guard window != 0 else { return }
        XSelectInput(display, window, 1 << 2 | 1 << 15 | 1 << 17)
        XStoreName(display, window, "\(title) - Workspace \(workspace + 1)")
    }

    func add(
        client: Window,
        title: String,
        pixmap: Pixmap,
        mask: Pixmap = 0,
        minimumSize: (width: Int, height: Int) = (16, 16),
        maximumSize: (width: Int, height: Int) = (50, 50),
        foreground: String? = nil,
        background: String? = nil
    ) {
        if let index = entries.firstIndex(where: { $0.client == client }) {
            entries[index] = Entry(
                client: client, title: title, pixmap: pixmap, mask: mask,
                minimumSize: minimumSize, maximumSize: maximumSize,
                foreground: foreground, background: background
            )
        } else {
            entries.append(Entry(
                client: client, title: title, pixmap: pixmap, mask: mask,
                minimumSize: minimumSize, maximumSize: maximumSize,
                foreground: foreground, background: background
            ))
        }
        render()
    }

    func remove(client: Window) {
        entries.removeAll { $0.client == client }
        firstVisibleRow = min(firstVisibleRow, maximumFirstRow)
        render()
    }

    func client(at pointY: Int, x: Int) -> Window? {
        guard pointY >= titleHeight, pointY < titleHeight + visibleRows * cellHeight,
              x >= 4, x < 4 + columns * cellWidth else { return nil }
        let row = (pointY - titleHeight) / cellHeight + firstVisibleRow
        let column = (x - 4) / cellWidth
        let index = row * columns + column
        guard entries.indices.contains(index) else { return nil }
        return entries[index].client
    }

    private var maximumFirstRow: Int {
        max(0, (entries.count + columns - 1) / columns - visibleRows)
    }

    func handleScroll(button: UInt32, x: Int, y: Int) -> Bool {
        let delta: Int
        if button == 4 {
            delta = -1
        } else if button == 5 {
            delta = 1
        } else if button == 1, x >= 4 + columns * cellWidth, y >= titleHeight {
            delta = y < titleHeight + visibleRows * cellHeight / 2 ? -1 : 1
        } else {
            return false
        }
        let next = min(maximumFirstRow, max(0, firstVisibleRow + delta))
        if next != firstVisibleRow {
            firstVisibleRow = next
            render()
        }
        return true
    }

    func show() {
        guard window != 0 else { return }
        XMapRaised(display, window)
        render()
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

    func render() {
        guard window != 0 else { return }
        let height = titleHeight + visibleRows * cellHeight
        XResizeWindow(display, window, UInt32(width), UInt32(height + 4))
        guard let drawing = OffscreenDrawing(blitter: blitter, drawable: window, width: Int32(width), height: Int32(height + 4)
        ) else { return }
        let surface = drawing.surface
        let context = drawing.context

        cairo_set_source_rgb(context, 0.88, 0.89, 0.90)
        cairo_rectangle(context, 0, 0, Double(width), Double(height + 4))
        cairo_fill(context)
        cairo_set_source_rgb(context, 0.34, 0.43, 0.53)
        cairo_rectangle(context, 2, 2, Double(width - 4), Double(titleHeight - 2))
        cairo_fill(context)
        CairoFonts.select(context, "Sans", bold: true)
        cairo_set_font_size(context, 12)
        cairo_set_source_rgb(context, 1, 1, 1)
        title.withCString {
            cairo_move_to(context, 10, 19)
            cairo_show_text(context, $0)
        }

        for (index, entry) in entries.enumerated() {
            let column = index % columns
            let row = index / columns - firstVisibleRow
            guard row >= 0, row < visibleRows else { continue }
            let x = Double(4 + column * cellWidth)
            let y = Double(titleHeight + row * cellHeight)
            cairo_set_source_rgb(context, 0.78, 0.79, 0.80)
            cairo_rectangle(context, x + 2, y + 2, Double(cellWidth - 4), Double(cellHeight - 4))
            cairo_fill(context)
            cairo_set_source_rgb(context, 0.96, 0.97, 0.97)
            cairo_rectangle(context, x + 34, y + 7, 44, 38)
            cairo_fill(context)
            cairo_set_source_rgb(context, 0.37, 0.43, 0.49)
            cairo_rectangle(context, x + 41, y + 14, 30, 23)
            cairo_stroke(context)
            cairo_save(context)
            cairo_rectangle(context, x + 5, y + 52, Double(cellWidth - 10), 18)
            cairo_clip(context)
            CairoFonts.select(context, "Sans", bold: false)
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
        if maximumFirstRow > 0 {
            let barX = Double(4 + columns * cellWidth)
            let barHeight = Double(visibleRows * cellHeight)
            let totalRows = maximumFirstRow + visibleRows
            let thumbHeight = max(16, barHeight * Double(visibleRows) / Double(totalRows))
            let thumbY = Double(titleHeight)
                + (barHeight - thumbHeight) * Double(firstVisibleRow) / Double(maximumFirstRow)
            cairo_set_source_rgb(context, 0.62, 0.64, 0.66)
            cairo_rectangle(context, barX, Double(titleHeight), Double(width) - barX, barHeight)
            cairo_fill(context)
            cairo_set_source_rgb(context, 0.85, 0.86, 0.87)
            cairo_rectangle(context, barX + 1, thumbY, Double(width) - barX - 2, thumbHeight)
            cairo_fill(context)
        }
        drawing.present()
        for (index, entry) in entries.enumerated() {
            let row = index / columns - firstVisibleRow
            if row >= 0 && row < visibleRows { drawIcon(entry, index: index) }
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
        guard Int(sourceWidth) >= entry.minimumSize.width,
              Int(sourceHeight) >= entry.minimumSize.height else { return }

        let column = index % columns
        let row = index / columns - firstVisibleRow
        let cellX = 4 + column * cellWidth
        let cellY = titleHeight + row * cellHeight
        let copyWidth = min(sourceWidth, UInt32(min(44, entry.maximumSize.width)))
        let copyHeight = min(sourceHeight, UInt32(min(38, entry.maximumSize.height)))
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
            let colormap = XDefaultColormapOfScreen(screen)
            let foreground = resolvePixel(
                entry.foreground, fallback: XBlackPixelOfScreen(screen), colormap: colormap
            )
            let background = resolvePixel(
                entry.background, fallback: XWhitePixelOfScreen(screen), colormap: colormap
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
}
