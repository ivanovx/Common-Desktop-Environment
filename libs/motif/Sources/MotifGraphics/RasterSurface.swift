import CCairo

/// A reusable Cairo image surface (CAIRO_FORMAT_RGB24, i.e. x8r8g8b8).
///
/// Drawing happens in client memory, so a surface can be rasterized on any
/// thread; only the upload (XImageBlitter) needs the X thread. Capacity grows
/// in steps so interactive resizing reuses the same buffer instead of
/// reallocating it for every pixel of change.
public final class RasterSurface {
    public init() {}
    public private(set) var surface: OpaquePointer?
    public private(set) var width = 0
    public private(set) var height = 0
    private var capacityWidth = 0
    private var capacityHeight = 0
    private static let growthStep = 128

    deinit {
        if let surface { cairo_surface_destroy(surface) }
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
        let tooSmall = width > capacityWidth || height > capacityHeight
        // Release a buffer that is more than four times larger than needed.
        let wasteful = capacityWidth * capacityHeight > max(4 * width * height, 64 * 64)
        if surface == nil || tooSmall || wasteful {
            if let surface { cairo_surface_destroy(surface) }
            capacityWidth = Self.roundUp(width)
            capacityHeight = Self.roundUp(height)
            let created = cairo_image_surface_create(
                CAIRO_FORMAT_RGB24, Int32(capacityWidth), Int32(capacityHeight)
            )
            guard let created, cairo_surface_status(created) == CAIRO_STATUS_SUCCESS else {
                if let created { cairo_surface_destroy(created) }
                surface = nil
                capacityWidth = 0
                capacityHeight = 0
                self.width = 0
                self.height = 0
                return false
            }
            surface = created
        }
        self.width = width
        self.height = height
        return true
    }

    /// Run `body` with a fresh Cairo context; the surface is flushed after.
    public func draw(_ body: (OpaquePointer) -> Void) {
        draw(clip: PixelRect(x: 0, y: 0, width: width, height: height), body)
    }

    /// Like draw(_:), restricted to `clip`: pixels outside keep their
    /// previous content, so a widget can repaint one row or button only.
    public func draw(clip: PixelRect, _ body: (OpaquePointer) -> Void) {
        let area = clip.intersection(PixelRect(x: 0, y: 0, width: width, height: height))
        guard !area.isEmpty, let surface, let context = cairo_create(surface) else { return }
        if cairo_status(context) == CAIRO_STATUS_SUCCESS {
            cairo_rectangle(context, Double(area.x), Double(area.y), Double(area.width), Double(area.height))
            cairo_clip(context)
            body(context)
        }
        cairo_destroy(context)
        cairo_surface_flush(surface)
    }

    public var stride: Int { surface.map { Int(cairo_image_surface_get_stride($0)) } ?? 0 }
    public var bufferWidth: Int { capacityWidth }
    public var bufferHeight: Int { capacityHeight }
    public var data: UnsafeMutablePointer<UInt8>? { surface.flatMap { cairo_image_surface_get_data($0) } }

    private static func roundUp(_ value: Int) -> Int {
        ((value + growthStep - 1) / growthStep) * growthStep
    }
}
