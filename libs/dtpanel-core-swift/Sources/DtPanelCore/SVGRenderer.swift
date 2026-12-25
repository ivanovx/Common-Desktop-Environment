import Foundation
import DtPanelCairo

// SVG icons through librsvg. The library is opened at run time, as the C
// bridge this replaces did, so a system without librsvg still runs (the
// icons are then not drawn).

private struct RSVG {
    typealias NewFromFile = @convention(c) (UnsafePointer<CChar>?, UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> OpaquePointer?
    typealias RenderDocument = @convention(c) (OpaquePointer?, OpaquePointer?, UnsafeRawPointer?,
                                               UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32
    typealias Free = @convention(c) (UnsafeMutableRawPointer?) -> Void

    let newFromFile: NewFromFile
    let renderDocument: RenderDocument
    let unref: Free
    let errorFree: Free?

    static let shared: RSVG? = {
        #if os(macOS)
        let names = (["librsvg-2.dylib", "/opt/homebrew/lib/librsvg-2.dylib"],
                     ["libgobject-2.0.dylib", "/opt/homebrew/lib/libgobject-2.0.dylib"],
                     ["libglib-2.0.dylib", "/opt/homebrew/lib/libglib-2.0.dylib"])
        #else
        let names = (["librsvg-2.so.2", "librsvg-2.so"], ["libgobject-2.0.so.0", "libgobject-2.0.so"],
                     ["libglib-2.0.so.0", "libglib-2.0.so"])
        #endif
        func open(_ candidates: [String]) -> UnsafeMutableRawPointer? {
            candidates.lazy.compactMap { dlopen($0, RTLD_NOW | RTLD_LOCAL) }.first
        }
        guard let rsvg = open(names.0), let gobject = open(names.1), let glib = open(names.2),
              let new = dlsym(rsvg, "rsvg_handle_new_from_file"),
              let render = dlsym(rsvg, "rsvg_handle_render_document"),
              let unref = dlsym(gobject, "g_object_unref") else { return nil }
        return RSVG(newFromFile: unsafeBitCast(new, to: NewFromFile.self),
                    renderDocument: unsafeBitCast(render, to: RenderDocument.self),
                    unref: unsafeBitCast(unref, to: Free.self),
                    errorFree: dlsym(glib, "g_error_free").map { unsafeBitCast($0, to: Free.self) })
    }()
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
    // RsvgRectangle: x, y, width, height as doubles.
    let viewport: [Double] = [0, 0, Double(width), Double(height)]
    let ok = viewport.withUnsafeBytes { rsvg.renderDocument(handle, cr, $0.baseAddress, &error) }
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
