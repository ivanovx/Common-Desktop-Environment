import CCairo
import CX11

/// One-shot off-screen repaint of a drawable.
///
/// The caller draws into `context`; `present()` uploads the finished image
/// in one XPutImage. Prefer RetainedSurface (MotifControls) for widgets
/// that are repainted often: it keeps the pixels between repaints so an
/// Expose costs one upload instead of a full redraw.
public struct OffscreenDrawing: ~Copyable {
    private let raster: RasterSurface
    private let blitter: XImageBlitter
    private let drawable: Drawable
    public let context: OpaquePointer

    /// The Cairo image surface being drawn into.
    public var surface: OpaquePointer { raster.surface! }

    /// `blitter` is shared and long-lived: creating one per repaint used to
    /// cost a GC allocation and an XListPixmapFormats round trip each time.
    public init?(blitter: XImageBlitter, drawable: Drawable, width: Int32, height: Int32) {
        let raster = RasterSurface()
        guard drawable != 0, raster.prepare(width: Int(width), height: Int(height)),
              let surface = raster.surface, let context = cairo_create(surface) else { return nil }
        self.raster = raster
        self.blitter = blitter
        self.drawable = drawable
        self.context = context
    }

    deinit {
        cairo_destroy(context)
    }

    /// Upload what has been drawn so far. X core drawing (icons copied with
    /// XCopyArea) must come after this call so it lands on top.
    public func present() {
        cairo_surface_flush(surface)
        blitter.put(raster, to: drawable)
    }
}
