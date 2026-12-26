import Foundation
import DtPanelCairo

// SVG icons through librsvg. The library is opened at run time, as the C
// bridge this replaces did, so a system without librsvg still runs (the
// icons are then not drawn).

private struct RSVG {
    typealias NewFromFile = @convention(c) (UnsafePointer<CChar>?, UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> OpaquePointer?
    typealias RenderDocument = @convention(c) (OpaquePointer?, OpaquePointer?, UnsafeRawPointer?,
                                               UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32
    typealias RenderCairo = @convention(c) (OpaquePointer?, OpaquePointer?) -> Int32
    /// RsvgDimensionData: int width, int height, double em, double ex.
    typealias GetDimensions = @convention(c) (OpaquePointer?, UnsafeMutableRawPointer?) -> Void
    typealias Free = @convention(c) (UnsafeMutableRawPointer?) -> Void

    let newFromFile: NewFromFile
    /// librsvg 2.46 and later.
    let renderDocument: RenderDocument?
    /// Older librsvg (FreeBSD's librsvg2 package is 2.40): scaled by hand.
    let renderCairo: RenderCairo?
    let getDimensions: GetDimensions?
    let unref: Free
    let errorFree: Free?

    static let shared: RSVG? = {
        let names = (["librsvg-2.so.2", "librsvg-2.so"], ["libgobject-2.0.so.0", "libgobject-2.0.so"],
                     ["libglib-2.0.so.0", "libglib-2.0.so"])
        func open(_ candidates: [String]) -> UnsafeMutableRawPointer? {
            candidates.lazy.compactMap { dlopen($0, RTLD_NOW | RTLD_LOCAL) }.first
        }
        guard let rsvg = open(names.0), let gobject = open(names.1), let glib = open(names.2),
              let new = dlsym(rsvg, "rsvg_handle_new_from_file"),
              let unref = dlsym(gobject, "g_object_unref") else { return nil }
        let document = dlsym(rsvg, "rsvg_handle_render_document").map { unsafeBitCast($0, to: RenderDocument.self) }
        let cairo = dlsym(rsvg, "rsvg_handle_render_cairo").map { unsafeBitCast($0, to: RenderCairo.self) }
        let dimensions = dlsym(rsvg, "rsvg_handle_get_dimensions").map { unsafeBitCast($0, to: GetDimensions.self) }
        guard document != nil || (cairo != nil && dimensions != nil) else { return nil }
        return RSVG(newFromFile: unsafeBitCast(new, to: NewFromFile.self),
                    renderDocument: document, renderCairo: cairo, getDimensions: dimensions,
                    unref: unsafeBitCast(unref, to: Free.self),
                    errorFree: dlsym(glib, "g_error_free").map { unsafeBitCast($0, to: Free.self) })
    }()

    /// Draws the document fitted into width x height, centred, keeping its
    /// aspect ratio, as rsvg_handle_render_document does. Nonzero when drawn.
    func render(_ handle: OpaquePointer, _ cr: OpaquePointer?, width: Int32, height: Int32,
                error: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32 {
        if let renderDocument {
            // RsvgRectangle: x, y, width, height as doubles.
            let viewport: [Double] = [0, 0, Double(width), Double(height)]
            return viewport.withUnsafeBytes { renderDocument(handle, cr, $0.baseAddress, error) }
        }
        guard let renderCairo, let getDimensions else { return 0 }
        // Room for two ints and two doubles, aligned as the C struct.
        var size = [Int32](repeating: 0, count: 6)
        size.withUnsafeMutableBytes { getDimensions(handle, $0.baseAddress) }
        guard size[0] > 0, size[1] > 0 else { return 0 }
        let scale = min(Double(width) / Double(size[0]), Double(height) / Double(size[1]))
        cairo_save(cr)
        cairo_translate(cr, (Double(width) - Double(size[0]) * scale) / 2, (Double(height) - Double(size[1]) * scale) / 2)
        cairo_scale(cr, scale, scale)
        let ok = renderCairo(handle, cr)
        cairo_restore(cr)
        return ok
    }
}

/// `dtpanel_svg_render`, or the same picture from the cache on disk: then
/// librsvg is not even loaded.
public func cachedSVG(_ path: String, _ width: Int32, _ height: Int32, _ pixels: UnsafeMutablePointer<UInt32>?, _ count: Int) -> Int32 {
    cachedSVG(path, width, height, pixels, count, cache: .shared)
}

func cachedSVG(_ path: String, _ width: Int32, _ height: Int32, _ pixels: UnsafeMutablePointer<UInt32>?, _ count: Int,
               cache: SVGCache?) -> Int32 {
    guard let pixels, width > 0, height > 0, count >= Int(width) * Int(height) else { return 0 }
    if cache?.read(path, width, height, into: pixels) == true { return 1 }
    let drawn = dtpanel_svg_render(path, width, height, pixels, count)
    if drawn != 0 { cache?.write(path, width, height, pixels) }
    return drawn
}

/// Draws the SVG file at `path` into `count` ARGB32 pixels of width x height
/// (premultiplied, as Cairo keeps them). 1 when drawn, 0 if not. The same
/// contract as the C function of this name it replaces.
func dtpanel_svg_render(_ path: UnsafePointer<CChar>?, _ width: Int32, _ height: Int32,
              _ pixels: UnsafeMutablePointer<UInt32>?, _ count: Int) -> Int32 {
    guard let path, let pixels, width > 0, height > 0, count >= Int(width) * Int(height),
          let rsvg = RSVG.shared else { return 0 }
    var error: UnsafeMutableRawPointer?
    guard let handle = rsvg.newFromFile(path, &error) else {
        if let error { rsvg.errorFree?(error) }
        return 0
    }
    defer { rsvg.unref(UnsafeMutableRawPointer(handle)) }
    let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height)
    let cr = cairo_create(surface)
    defer {
        cairo_destroy(cr)
        cairo_surface_destroy(surface)
    }
    cairo_set_operator(cr, CAIRO_OPERATOR_CLEAR)
    cairo_paint(cr)
    cairo_set_operator(cr, CAIRO_OPERATOR_OVER)
    let ok = rsvg.render(handle, cr, width: width, height: height, error: &error)
    cairo_surface_flush(surface)
    if ok != 0 && cairo_status(cr) == CAIRO_STATUS_SUCCESS && cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS,
       let data = cairo_image_surface_get_data(surface) {
        let stride = Int(cairo_image_surface_get_stride(surface))
        for y in 0..<Int(height) {
            memcpy(pixels + y * Int(width), data + y * stride, Int(width) * 4)
        }
    }
    if let error { rsvg.errorFree?(error) }
    return ok != 0 ? 1 : 0
}
