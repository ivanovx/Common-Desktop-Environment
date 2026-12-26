import CCairo
import CX11

/// Owns a Cairo surface and context backed by an Xlib drawable.
/// cairo_xlib_surface_create can return an error surface; keeping cleanup in
/// this owner prevents early-return paths from leaking either Cairo object.
/// A value with one owner: no heap object, no reference counting.
public struct CairoXlibContext: ~Copyable {
    public let surface: OpaquePointer
    public let context: OpaquePointer

    public init?(display: OpaquePointer, drawable: Drawable, visual: UnsafeMutablePointer<Visual>,
          width: Int32, height: Int32) {
        guard width > 0, height > 0,
              let surface = cairo_xlib_surface_create(display, drawable, visual, width, height) else {
            return nil
        }
        guard cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS else {
            cairo_surface_destroy(surface)
            return nil
        }
        guard let context = cairo_create(surface) else {
            cairo_surface_destroy(surface)
            return nil
        }
        guard cairo_status(context) == CAIRO_STATUS_SUCCESS else {
            cairo_destroy(context)
            cairo_surface_destroy(surface)
            return nil
        }
        self.surface = surface
        self.context = context
    }

    deinit {
        cairo_destroy(context)
        cairo_surface_destroy(surface)
    }
}
