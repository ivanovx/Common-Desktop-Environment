import CCairo
import CX11
import CXext
import MotifTheme
import MotifX11
#if canImport(Glibc)
import Glibc
#endif

/// Uploads RasterSurface pixels to X drawables with core XPutImage.
///
/// The WM rasterizes in client memory and sends finished pixels in one
/// request per strip. This keeps window chrome off XRender entirely (no
/// Picture objects to create, leak or have rejected with BadMatch, the
/// failure mode that took Xephyr down) and makes drawing cost independent
/// of the server's Render implementation.
///
/// Direct upload needs a TrueColor visual whose pixels are 32-bit x8r8g8b8,
/// which is what every 24/32-bit Linux X server provides. Other visuals fall
/// back to letting Cairo convert through a temporary Xlib surface.
///
/// Rasters handed to `share(_:)` live in MIT-SHM segments when the server
/// is local: XShmPutImage then passes only the rectangle, not the pixels.
/// Before such a raster is drawn into again, `finishUploads()` waits (one
/// XSync, only if a shared upload is outstanding) until the server has read
/// it. Share only rasters that are drawn on the X thread.
public final class XImageBlitter {
    public let display: OpaquePointer
    private let visual: UnsafeMutablePointer<Visual>
    private let depth: Int32
    private let direct: Bool
    public private(set) var gc: GC?
    public private(set) var isClosed = false
    /// MIT-SHM is usable: local server, direct pixel format, not disabled
    /// with CDE_NO_SHM.
    public private(set) var canShare: Bool
    /// A shared upload was sent and the server may still be reading.
    private var sharedUploadPending = false

    /// `followsScale`: the program draws in logical pixels; false for one that
    /// sizes its interface by itself.
    public init(display: OpaquePointer, root: Window, visual: UnsafeMutablePointer<Visual>, depth: Int32, followsScale: Bool = true) {
        // Every client makes its blitter before it starts any workers.
        ProcessMemory.limitArenas()
        if followsScale { DisplayScale.configure(display) }
        self.display = display
        self.visual = visual
        self.depth = depth
        gc = XCreateGC(display, root, 0, nil)
        let trueColor: Int32 = 4
        let masksMatch = visual.pointee.red_mask == 0xFF0000
            && visual.pointee.green_mask == 0x00FF00
            && visual.pointee.blue_mask == 0x0000FF
        direct = visual.pointee.`class` == trueColor && masksMatch
            && (depth == 24 || depth == 32)
            && Self.bitsPerPixel(display: display, depth: depth) == 32
        canShare = direct && XShmQueryExtension(display) != 0 && getenv("CDE_NO_SHM") == nil
    }

    public func close() {
        finishUploads()
        if let gc { XFreeGC(display, gc) }
        gc = nil
        isClosed = true
    }

    /// Lets `raster` keep its pixels in shared memory from its next allocation.
    public func share(_ raster: RasterSurface) {
        if canShare { raster.sharer = self }
    }

    /// Waits until the server has read every shared upload.
    public func finishUploads() {
        guard sharedUploadPending, !isClosed else { return }
        XSync(display, 0)
        sharedUploadPending = false
    }

    func makeSegment(size: Int) -> SharedSegment? {
        guard canShare, !isClosed else { return nil }
        guard let segment = SharedSegment(blitter: self, size: size) else {
            canShare = false // e.g. a remote server: use XPutImage from now on
            return nil
        }
        return segment
    }

    /// Copy `width` x `height` pixels at (`sourceX`, `sourceY`) of `raster`
    /// to (`x`, `y`) of `drawable`, all in the pixels of the raster: a scaled
    /// raster takes logical ones.
    public func put(_ raster: RasterSurface, sourceX: Int = 0, sourceY: Int = 0,
             width: Int, height: Int, to drawable: Drawable, x: Int, y: Int) {
        let scale = raster.scale
        let (sourceX, sourceY, width, height) = (sourceX * scale, sourceY * scale, width * scale, height * scale)
        let (x, y) = (x * scale, y * scale)
        guard width > 0, height > 0, let gc, let data = raster.data,
              sourceX + width <= raster.bufferWidth, sourceY + height <= raster.bufferHeight else { return }
        if direct {
            var image = XImage()
            image.width = Int32(raster.bufferWidth)
            image.height = Int32(raster.bufferHeight)
            image.xoffset = 0
            image.format = 2 // ZPixmap
            image.data = UnsafeMutableRawPointer(data).assumingMemoryBound(to: CChar.self)
            image.byte_order = Self.hostByteOrder
            image.bitmap_unit = 32
            image.bitmap_bit_order = Self.hostByteOrder
            image.bitmap_pad = 32
            image.depth = depth
            image.bytes_per_line = Int32(raster.stride)
            image.bits_per_pixel = 32
            image.red_mask = 0xFF0000
            image.green_mask = 0x00FF00
            image.blue_mask = 0x0000FF
            guard XInitImage(&image) != 0 else { return }
            if let segment = raster.segment {
                image.obdata = UnsafeMutableRawPointer(segment.info).assumingMemoryBound(to: CChar.self)
                XShmPutImage(display, drawable, gc, &image, Int32(sourceX), Int32(sourceY),
                             Int32(x), Int32(y), UInt32(width), UInt32(height), 0)
                sharedUploadPending = true
            } else {
                XPutImage(display, drawable, gc, &image, Int32(sourceX), Int32(sourceY),
                          Int32(x), Int32(y), UInt32(width), UInt32(height))
            }
            return
        }
        guard let source = raster.surface,
              let target = CairoXlibContext(
                display: display, drawable: drawable, visual: visual,
                width: Int32(x + width), height: Int32(y + height)
              ) else { return }
        cairo_set_operator(target.context, CAIRO_OPERATOR_SOURCE)
        cairo_rectangle(target.context, Double(x), Double(y), Double(width), Double(height))
        // The source brings its device scale along.
        cairo_scale(target.context, Double(scale), Double(scale))
        cairo_set_source_surface(target.context, source, Double(x - sourceX) / Double(scale), Double(y - sourceY) / Double(scale))
        cairo_pattern_set_filter(cairo_get_source(target.context), CAIRO_FILTER_NEAREST)
        cairo_fill(target.context)
        cairo_surface_flush(target.surface)
    }

    /// Whole-surface convenience upload.
    public func put(_ raster: RasterSurface, to drawable: Drawable, x: Int = 0, y: Int = 0) {
        put(raster, width: raster.width, height: raster.height, to: drawable, x: x, y: y)
    }

    /// Upload one damaged area: the same rectangle in raster and drawable.
    public func put(_ raster: RasterSurface, rect: PixelRect, to drawable: Drawable) {
        let area = rect.intersection(PixelRect(x: 0, y: 0, width: raster.width, height: raster.height))
        guard !area.isEmpty else { return }
        put(raster, sourceX: area.x, sourceY: area.y, width: area.width, height: area.height,
            to: drawable, x: area.x, y: area.y)
    }

    public var visualPointer: UnsafeMutablePointer<Visual> { visual }
    public var isDirect: Bool { direct }

    /// Pixel value for an RGBColor.
    public func pixel(_ color: RGBColor, colormap: Colormap) -> UInt {
        pixel(red: color.red, green: color.green, blue: color.blue, colormap: colormap)
    }

    /// Pixel value for `color` in this visual (TrueColor fast path).
    public func pixel(red: Double, green: Double, blue: Double, colormap: Colormap) -> UInt {
        if direct {
            let r = UInt((red * 255).rounded()) & 0xFF
            let g = UInt((green * 255).rounded()) & 0xFF
            let b = UInt((blue * 255).rounded()) & 0xFF
            return (r << 16) | (g << 8) | b
        }
        var color = XColor()
        color.red = UInt16((red * 65_535).rounded())
        color.green = UInt16((green * 65_535).rounded())
        color.blue = UInt16((blue * 65_535).rounded())
        color.flags = 7
        return XAllocColor(display, colormap, &color) != 0 ? color.pixel : 0
    }

    private static var hostByteOrder: Int32 {
        // LSBFirst = 0, MSBFirst = 1. Xlib swaps when the server differs.
        UInt32(1).littleEndian == 1 ? 0 : 1
    }

    private static func bitsPerPixel(display: OpaquePointer, depth: Int32) -> Int32 {
        var count: Int32 = 0
        guard let formats = XListPixmapFormats(display, &count) else { return 0 }
        defer { XFree(formats) }
        for index in 0..<Int(count) where formats[index].depth == depth {
            return formats[index].bits_per_pixel
        }
        return 0
    }
}
