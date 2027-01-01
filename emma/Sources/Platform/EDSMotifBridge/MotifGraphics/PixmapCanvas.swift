import CCairo
import EDSGeometry
import CX11
import MotifTheme
import MotifX11

/// Draws in a window with Xlib: rectangles, lines, bevels and text in the
/// fonts of the server. The drawing goes to a pixmap; `present` copies it to
/// the window.
///
/// Every coordinate is logical; `px` makes pixels of the screen of them.
public final class PixmapCanvas {
    public let display: OpaquePointer
    public let screen: Int32
    public let root: Window
    public let visual: UnsafeMutablePointer<Visual>
    public let depth: Int32
    public let colormap: Colormap
    private var colorCache: [PixelColor: UInt] = [:]
    private var allocatedColorPixels: [UInt] = []
    private var font: UnsafeMutablePointer<XFontStruct>?
    private var isClosed = false
    /// `Convex` and `CoordModeOrigin` of X.h.
    private static let convex: Int32 = 2, originMode: Int32 = 0

    public private(set) var window: Window = 0
    public private(set) var gc: GC?
    public private(set) var backing: Pixmap = 0
    public private(set) var width = 1
    public private(set) var height = 1
    /// Cairo surface over `backing`, recreated when the buffer is replaced.
    private var cairoSurface: OpaquePointer?
    /// Drawing is limited to these rectangles.
    private var clip: [PixelRect]?

    public static let defaultFonts = [
        "-*-helvetica-medium-r-normal-*-10-*-*-*-*-*-iso8859-1",
        "-*-helvetica-medium-r-normal-*-12-*-*-*-*-*-iso8859-1",
        "-*-*-medium-r-normal-*-12-*-*-*-*-*-*-*", "fixed", "6x13",
    ]

    /// Uses the first of `fonts` that the server has.
    public init?(display: OpaquePointer, fonts: [String] = defaultFonts) {
        self.display = display
        DisplayScale.configure(display)
        screen = XDefaultScreen(display)
        root = XRootWindow(display, screen)
        guard let visual = XDefaultVisual(display, screen) else { return nil }
        self.visual = visual
        depth = XDefaultDepth(display, screen)
        colormap = XDefaultColormap(display, screen)
        for name in fonts {
            font = XLoadQueryFont(display, Self.scaledFont(name))
            if font != nil { break }
        }
    }

    deinit { close() }

    /// Releases the X resources held by this canvas. The X window itself is
    /// owned by the program, which destroys it before it closes the canvas.
    public func close() {
        guard !isClosed else { return }
        isClosed = true
        releaseCairo()
        if let gc { XFreeGC(display, gc); self.gc = nil }
        if backing != 0 { XFreePixmap(display, backing); backing = 0 }
        if let font { XFreeFont(display, font); self.font = nil }
        if !allocatedColorPixels.isEmpty {
            var pixels = allocatedColorPixels
            pixels.withUnsafeMutableBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                XFreeColors(display, colormap, base, Int32(buffer.count), 0)
            }
            allocatedColorPixels.removeAll(keepingCapacity: false)
        }
        colorCache.removeAll(keepingCapacity: false)
    }

    /// Xlib keeps the size from the start of the connection; a resolution
    /// change is reported by the root window and recorded here.
    public private(set) lazy var screenWidth = DisplayScale.screenWidth(display, screen)
    public private(set) lazy var screenHeight = DisplayScale.screenHeight(display, screen)

    /// Returns whether the size really changed.
    public func screenResized(width: Int, height: Int) -> Bool {
        guard width > 0, height > 0, width != screenWidth || height != screenHeight else { return false }
        screenWidth = width
        screenHeight = height
        return true
    }

    public var fontAscent: Int { font.map { Self.logicalUp($0.pointee.ascent) } ?? 10 }
    public var charWidth: Int { max(1, textWidth("M")) }
    public var fontHeight: Int { font.map { Self.logicalUp($0.pointee.ascent + $0.pointee.descent) } ?? 12 }

    @inline(__always) private func px(_ value: Int) -> Int32 { Int32(DisplayScale.physical(value)) }
    @inline(__always) private func size(_ value: Int) -> UInt32 { UInt32(DisplayScale.physical(value)) }

    /// A measure of the server in logical pixels, rounded up: text always fits.
    private static func logicalUp(_ value: Int32) -> Int { (Int(value) + DisplayScale.factor - 1) / DisplayScale.factor }

    /// The name with the pixel size for the scale of the screen.
    private static func scaledFont(_ name: String) -> String {
        guard DisplayScale.factor > 1 else { return name }
        if !name.hasPrefix("-") { return name == "fixed" ? "10x20" : name }
        var fields = name.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard fields.count > 7, let pixels = Int(fields[7]) else { return name }
        fields[7] = String(DisplayScale.physical(pixels))
        return fields.joined(separator: "-")
    }

    // MARK: window

    /// Makes a window that is not mapped yet; `overrideRedirect` keeps the window manager away from it.
    public func makeWindow(x: Int, y: Int, width w: Int, height h: Int, overrideRedirect: Bool,
                           background: PixelColor, eventMask: Int) -> Window {
        let win = XCreateSimpleWindow(display, root, px(x), px(y), size(max(w, 1)), size(max(h, 1)),
                                      0, 0, pixel(background))
        guard win != 0 else { return 0 }
        if overrideRedirect {
            var attrs = XSetWindowAttributes()
            attrs.override_redirect = 1
            XChangeWindowAttributes(display, win, XWindowAttributeMask.overrideRedirect, &attrs)
        }
        XSelectInput(display, win, eventMask)
        return win
    }

    /// Draws for `win` from now on (makes the GC and the buffer).
    public func attach(window win: Window, width w: Int, height h: Int) {
        guard !isClosed, win != 0, let createdGC = XCreateGC(display, win, 0, nil) else { return }
        window = win
        gc = createdGC
        // Without an event for every copy.
        XSetGraphicsExposures(display, createdGC, 0)
        if let f = font, let gc = gc { XSetFont(display, gc, f.pointee.fid) }
        resizeBuffer(width: w, height: h)
    }

    public func resizeBuffer(width w: Int, height h: Int) {
        guard !isClosed, window != 0 else { return }
        let newWidth = max(w, 1)
        let newHeight = max(h, 1)
        let replacement = XCreatePixmap(display, window, size(newWidth), size(newHeight), UInt32(depth))
        guard replacement != 0 else { return }
        releaseCairo()
        if backing != 0 { XFreePixmap(display, backing) }
        backing = replacement
        width = newWidth
        height = newHeight
    }

    /// Draws with Cairo into the back buffer, between the Xlib primitives.
    /// The shared Motif painters (Launch button, LCD clock) use this, so
    /// the panel matches dtwm's built-in one pixel for pixel.
    public func withCairo(_ body: (OpaquePointer) -> Void) {
        guard !isClosed, backing != 0 else { return }
        if cairoSurface == nil {
            cairoSurface = cairo_xlib_surface_create(display, backing, visual, px(width), px(height))
            if let cairoSurface {
                cairo_surface_set_device_scale(cairoSurface, Double(DisplayScale.factor), Double(DisplayScale.factor))
            }
        }
        guard let surface = cairoSurface, let context = cairo_create(surface) else { return }
        if let clip { CairoDrawing.clip(context, to: clip) }
        body(context)
        cairo_destroy(context)
        cairo_surface_flush(surface)
    }

    private func releaseCairo() {
        if let cairoSurface {
            cairo_surface_finish(cairoSurface)
            cairo_surface_destroy(cairoSurface)
        }
        cairoSurface = nil
    }

    /// Runs `body` with all drawing, by Xlib and by Cairo, kept inside `rects`.
    public func clipped(to rects: [PixelRect], _ body: () -> Void) {
        guard let gc else { return }
        var area = rects.map {
            XRectangle(x: Int16(clamping: px($0.x)), y: Int16(clamping: px($0.y)),
                       width: UInt16(clamping: size($0.width)), height: UInt16(clamping: size($0.height)))
        }
        XSetClipRectangles(display, gc, 0, 0, &area, Int32(area.count), 0 /* Unsorted */)
        clip = rects
        body()
        clip = nil
        XSetClipMask(display, gc, 0)
    }

    /// Moves the pixels of an area of the back buffer, on the server.
    public func move(_ shift: SceneShift) {
        guard let gc, backing != 0 else { return }
        let area = shift.area
        clipped(to: [area]) {
            XCopyArea(display, backing, backing, gc, px(area.x), px(area.y), size(area.width), size(area.height),
                      px(area.x), px(area.y + shift.dy))
        }
    }

    /// Copies `rects` of the back buffer to the window.
    public func present(_ rects: [PixelRect]) {
        guard let gc = gc, backing != 0 else { return }
        for rect in rects {
            XCopyArea(display, backing, window, gc, px(rect.x), px(rect.y), size(rect.width), size(rect.height), px(rect.x), px(rect.y))
        }
        XFlush(display)
    }

    // MARK: colors

    public func pixel(_ c: PixelColor) -> UInt {
        if let p = colorCache[c] { return p }
        var xc = XColor()
        xc.red = UInt16(c.red * 257)
        xc.green = UInt16(c.green * 257)
        xc.blue = UInt16(c.blue * 257)
        xc.flags = 7 // DoRed | DoGreen | DoBlue
        guard XAllocColor(display, colormap, &xc) != 0 else {
            let fallback = UInt(XBlackPixel(display, screen))
            colorCache[c] = fallback
            return fallback
        }
        colorCache[c] = xc.pixel
        allocatedColorPixels.append(xc.pixel)
        return xc.pixel
    }

    private func setFG(_ c: PixelColor) {
        if let gc = gc { XSetForeground(display, gc, pixel(c)) }
    }

    // MARK: shapes

    public func fill(_ r: PixelRect, _ c: PixelColor) {
        guard let gc = gc, backing != 0, r.width > 0, r.height > 0 else { return }
        setFG(c)
        XFillRectangle(display, backing, gc, px(r.x), px(r.y), size(r.width), size(r.height))
    }

    public func line(_ x1: Int, _ y1: Int, _ x2: Int, _ y2: Int, _ c: PixelColor) {
        guard let gc = gc, backing != 0 else { return }
        setFG(c)
        if DisplayScale.factor > 1, x1 == x2 || y1 == y2 {
            // Whole logical pixels, as at scale 1.
            XFillRectangle(display, backing, gc, px(min(x1, x2)), px(min(y1, y2)), size(abs(x2 - x1) + 1), size(abs(y2 - y1) + 1))
        } else {
            XDrawLine(display, backing, gc, px(x1), px(y1), px(x2), px(y2))
        }
    }

    public func ellipse(_ r: PixelRect, fill filled: Bool, _ c: PixelColor) {
        guard let gc = gc, backing != 0 else { return }
        setFG(c)
        if filled {
            XFillArc(display, backing, gc, px(r.x), px(r.y), size(r.width), size(r.height), 0, 360 * 64)
        } else {
            XDrawArc(display, backing, gc, px(r.x), px(r.y), size(r.width), size(r.height), 0, 360 * 64)
        }
    }

    public func triangle(_ p: [(Int, Int)], _ c: PixelColor) {
        guard let gc = gc, backing != 0, p.count == 3 else { return }
        setFG(c)
        var pts = p.map { XPoint(x: Int16(px($0.0)), y: Int16(px($0.1))) }
        XFillPolygon(display, backing, gc, &pts, 3, Self.convex, Self.originMode)
    }

    /// The edges of a raised or sunken rectangle.
    public func bevel(_ rect: PixelRect, base: PixelColor, raised: Bool, thickness: Int = 2) {
        BevelLines.draw(rect, base: base, raised: raised, thickness: thickness, line: line)
    }

    // MARK: text

    public func textWidth(_ s: String) -> Int {
        guard let f = font, !s.isEmpty else { return 0 }
        let units = Self.units(Array(s.utf16))
        return Self.logicalUp(XTextWidth16(f, units, Int32(units.count)))
    }

    /// For the fonts of the server a character has two bytes, the high one first.
    private static func units(_ characters: [UInt16]) -> [XChar2b] {
        characters.map { XChar2b(byte1: UInt8($0 >> 8), byte2: UInt8($0 & 0xFF)) }
    }

    /// `y` is the baseline.
    public func text(_ s: String, x: Int, baseline y: Int, _ c: PixelColor) {
        guard let gc = gc, backing != 0, font != nil, !s.isEmpty else { return }
        setFG(c)
        let units = Self.units(Array(s.utf16))
        XDrawString16(display, backing, gc, px(x), px(y), units, Int32(units.count))
    }

    /// Characters (UTF-16, one unit each) in columns of `charWidth`.
    public func textCells(_ characters: [UInt16], x: Int, baseline y: Int, _ c: PixelColor) {
        guard let gc = gc, backing != 0, font != nil, !characters.isEmpty else { return }
        setFG(c)
        let advance = charWidth
        let units = Self.units(characters)
        units.withUnsafeBufferPointer { p in
            guard DisplayScale.factor > 1, font.map({ Int($0.pointee.max_bounds.width) }) != DisplayScale.physical(advance) else {
                XDrawString16(display, backing, gc, px(x), px(y), p.baseAddress, Int32(units.count))
                return
            }
            // A letter is not a whole number of logical pixels wide: each goes to its own place.
            for index in units.indices {
                XDrawString16(display, backing, gc, px(x + index * advance), px(y), p.baseAddress.map { $0 + index }, 1)
            }
        }
    }

    public func centeredText(_ s: String, in r: PixelRect, _ c: PixelColor) {
        let w = textWidth(s)
        text(s, x: r.x + max(0, (r.width - w) / 2), baseline: r.y + (r.height + fontHeight) / 2 - 2, c)
    }
}
