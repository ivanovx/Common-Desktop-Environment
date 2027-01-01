import CCairo
import EDSGeometry
#if canImport(Glibc)
import Glibc
#endif
import MotifX11

/// A reusable Cairo image surface (CAIRO_FORMAT_RGB24, i.e. x8r8g8b8).
///
/// Drawing happens in client memory, so a surface can be rasterized on any
/// thread; only the upload (XImageBlitter) needs the X thread. Capacity grows
/// in steps so interactive resizing reuses the same buffer instead of
/// reallocating it for every pixel of change.
///
/// Sizes and rectangles are logical; the pixels behind them are `scale`
/// times more in each direction, and Cairo contexts of `surface` scale by
/// themselves.
public final class RasterSurface {
    public let scale: Int

    public init(scale: Int = DisplayScale.factor) { self.scale = scale }
    public private(set) var surface: OpaquePointer?
    public private(set) var width = 0
    public private(set) var height = 0
    /// Physical pixels.
    private var capacityWidth = 0
    private var capacityHeight = 0
    /// Set by XImageBlitter.share(_:): allocate in MIT-SHM memory.
    weak var sharer: XImageBlitter?
    /// The shared memory under `surface`, if it lives in one.
    private(set) var segment: SharedSegment?

    deinit {
        if let surface { cairo_surface_destroy(surface) }
        segment = nil
    }

    /// Frees the pixels; the next prepare() allocates them again. For
    /// windows that are hidden and may stay so for long.
    public func release() {
        if segment != nil { sharer?.finishUploads() }
        if let surface { cairo_surface_destroy(surface) }
        surface = nil
        segment = nil
        (width, height, capacityWidth, capacityHeight) = (0, 0, 0, 0)
    }


    /// Prepare a drawing area of `width` x `height`. Returns false when the
    /// area is empty or Cairo cannot allocate it.
    @discardableResult
    public func prepare(width: Int, height: Int) -> Bool {
        guard width > 0, height > 0 else {
            self.width = 0
            self.height = 0
            return false
        }
        // Callers draw right after prepare(), some straight into `surface`.
        if segment != nil { sharer?.finishUploads() }
        let pixelWidth = width * scale, pixelHeight = height * scale
        let tooSmall = pixelWidth > capacityWidth || pixelHeight > capacityHeight
        // Release a buffer that is more than four times larger than needed.
        // Compared with what would be allocated now, not with the bare size:
        // a thin strip must not be allocated anew on every repaint.
        let wasteful = capacityWidth * capacityHeight > max(4 * Self.roundUp(pixelWidth) * Self.roundUp(pixelHeight), 64 * 64)
        if surface == nil || tooSmall || wasteful {
            if let surface { cairo_surface_destroy(surface) }
            surface = nil
            segment = nil
            capacityWidth = Self.roundUp(pixelWidth)
            capacityHeight = Self.roundUp(pixelHeight)
            let created = allocate()
            guard let created, cairo_surface_status(created) == CAIRO_STATUS_SUCCESS else {
                if let created { cairo_surface_destroy(created) }
                surface = nil
                segment = nil
                capacityWidth = 0
                capacityHeight = 0
                self.width = 0
                self.height = 0
                return false
            }
            if scale != 1 { cairo_surface_set_device_scale(created, Double(scale), Double(scale)) }
            surface = created
        }
        self.width = width
        self.height = height
        return true
    }

    /// Attaching a segment costs two round trips and whole pages; below this
    /// size sending the pixels through the socket is cheaper.
    private static let sharedMinimum = 64 * 1024

    private func allocate() -> OpaquePointer? {
        let stride = Int(cairo_format_stride_for_width(CAIRO_FORMAT_RGB24, Int32(capacityWidth)))
        if let sharer, stride == capacityWidth * 4, stride * capacityHeight >= Self.sharedMinimum,
           let shared = sharer.makeSegment(size: stride * capacityHeight) {
            segment = shared
            return cairo_image_surface_create_for_data(
                shared.address.assumingMemoryBound(to: UInt8.self), CAIRO_FORMAT_RGB24,
                Int32(capacityWidth), Int32(capacityHeight), Int32(stride))
        }
        return cairo_image_surface_create(CAIRO_FORMAT_RGB24, Int32(capacityWidth), Int32(capacityHeight))
    }

    /// Run `body` with a fresh Cairo context; the surface is flushed after.
    public func draw(_ body: (OpaquePointer) -> Void) {
        draw(clip: PixelRect(x: 0, y: 0, width: width, height: height), body)
    }

    /// Like draw(_:), restricted to `clip`: pixels outside keep their
    /// previous content, so a widget can repaint one row or button only.
    public func draw(clip: PixelRect, _ body: (OpaquePointer) -> Void) {
        let area = clip.intersection(PixelRect(x: 0, y: 0, width: width, height: height))
        guard !area.isEmpty, let surface else { return }
        // The server may still be reading the previous upload.
        if segment != nil { sharer?.finishUploads() }
        guard let context = cairo_create(surface) else { return }
        if cairo_status(context) == CAIRO_STATUS_SUCCESS {
            cairo_rectangle(context, Double(area.x), Double(area.y), Double(area.width), Double(area.height))
            cairo_clip(context)
            body(context)
        }
        cairo_destroy(context)
        cairo_surface_flush(surface)
    }

    /// Moves the pixels of an area. Nothing may be reading them.
    public func move(_ shift: SceneShift) {
        let area = shift.area.intersection(PixelRect(x: 0, y: 0, width: width, height: height))
        let target = area.movedDown(by: shift.dy).intersection(area)
        guard !target.isEmpty, let surface, let data else { return }
        cairo_surface_flush(surface)
        let stride = stride, rows = target.height * scale
        let first = data + target.y * scale * stride + target.x * scale * 4
        // From the end that is not written over before it is read.
        for step in 0..<rows {
            let row = first + (shift.dy > 0 ? rows - 1 - step : step) * stride
            memmove(row, row - shift.dy * scale * stride, target.width * scale * 4)
        }
        cairo_surface_mark_dirty(surface)
    }

    public var stride: Int { surface.map { Int(cairo_image_surface_get_stride($0)) } ?? 0 }
    public var bufferWidth: Int { capacityWidth }
    public var bufferHeight: Int { capacityHeight }
    public var data: UnsafeMutablePointer<UInt8>? { surface.flatMap { cairo_image_surface_get_data($0) } }

    /// The step grows with the size: the edges of a frame are a few pixels
    /// thick, and 128 rows for them would take 30 times the memory.
    static func roundUp(_ value: Int) -> Int {
        let step = value <= 32 ? 8 : value <= 256 ? 32 : 128
        return (value + step - 1) / step * step
    }
}
