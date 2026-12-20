import CX11
import DtScreenCore

/// The colours of one screen.
struct ScreenInks {
    let black: UInt, white: UInt
    let ramp: [UInt]

    init(_ display: OpaquePointer, screen: Int32, saturation: Double, isMono: Bool) {
        black = XBlackPixel(display, screen)
        white = XWhitePixel(display, screen)
        var ramp: [UInt] = []
        if !isMono, XDisplayCells(display, screen) > 2 {
            for color in colorRamp(count: 64, saturation: saturation) {
                var cell = XColor()
                (cell.red, cell.green, cell.blue) = (UInt16(color.red) * 257, UInt16(color.green) * 257, UInt16(color.blue) * 257)
                guard XAllocColor(display, XDefaultColormap(display, screen), &cell) != 0 else { break }
                ramp.append(cell.pixel)
            }
        }
        self.ramp = ramp
    }
}

/// Draws in an X window. The window may belong to another program.
final class WindowCanvas: Canvas {
    private let display: OpaquePointer, window: Window
    private let gc: GC
    private let inks: ScreenInks
    let width: Int, height: Int
    private var foreground: UInt?

    init?(_ display: OpaquePointer, _ window: Window, inks: ScreenInks) {
        var attributes = XWindowAttributes()
        guard XGetWindowAttributes(display, window, &attributes) != 0, let gc = XCreateGC(display, window, 0, nil) else { return nil }
        (self.display, self.window, self.gc, self.inks) = (display, window, gc, inks)
        (width, height) = (Int(attributes.width), Int(attributes.height))
        XSetBackground(display, gc, inks.black)
    }

    private func use(_ ink: Ink) {
        let pixel: UInt
        switch ink {
        case .black: pixel = inks.black
        case .white: pixel = inks.white
        case .color(let index): pixel = inks.ramp.isEmpty ? inks.white : inks.ramp[index % inks.ramp.count]
        }
        if pixel != foreground { XSetForeground(display, gc, pixel) }
        foreground = pixel
    }

    func clear() {
        use(.black)
        XFillRectangle(display, window, gc, 0, 0, UInt32(width), UInt32(height))
    }

    func points(_ points: [Point], _ ink: Ink) {
        use(ink)
        var list = points.map { XPoint(x: $0.x, y: $0.y) }
        XDrawPoints(display, window, gc, &list, Int32(list.count), 0)
    }

    func segments(_ segments: [Segment], _ ink: Ink) {
        use(ink)
        var list = segments.map { XSegment(x1: $0.from.x, y1: $0.from.y, x2: $0.to.x, y2: $0.to.y) }
        XDrawSegments(display, window, gc, &list, Int32(list.count))
    }

    func boxes(_ boxes: [Box], _ ink: Ink) {
        use(ink)
        var list = boxes.map { XRectangle(x: $0.origin.x, y: $0.origin.y, width: $0.width, height: $0.height) }
        XFillRectangles(display, window, gc, &list, Int32(list.count))
    }

    func bitmap(_ bitmap: Bitmap, at point: Point, _ ink: Ink) {
        use(ink)
        var bits = bitmap.bits.map { CChar(bitPattern: $0) }
        bits.withUnsafeMutableBufferPointer { buffer in
            var image = XImage()
            (image.width, image.height) = (Int32(bitmap.width), Int32(bitmap.height))
            image.format = 0 // XYBitmap
            (image.byte_order, image.bitmap_bit_order) = (0, 0) // LSBFirst
            (image.bitmap_unit, image.bitmap_pad, image.depth, image.bits_per_pixel) = (8, 8, 1, 1)
            image.bytes_per_line = Int32((bitmap.width + 7) / 8)
            image.data = buffer.baseAddress
            guard XInitImage(&image) != 0 else { return }
            XPutImage(display, window, gc, &image, 0, 0, Int32(point.x), Int32(point.y), UInt32(bitmap.width), UInt32(bitmap.height))
        }
    }
}
