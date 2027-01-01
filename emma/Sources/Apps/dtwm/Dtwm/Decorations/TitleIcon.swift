import CCairo
import MotifX11

/// Application icon of a title bar, from _NET_WM_ICON, scaled once to the
/// size it is drawn at. Immutable, so rasterizer workers can read it.
final class TitleIcon: Equatable {
    /// Logical pixels; `surface` carries the scale of the screen.
    static let size = 16
    private static let pixelSize = size * DisplayScale.factor
    /// 32-bit values read from the property; room for common icon sets
    /// without pulling megabytes for clients that ship huge images.
    static let propertyLimit = 1 << 18

    let surface: OpaquePointer

    static func == (lhs: TitleIcon, rhs: TitleIcon) -> Bool { lhs === rhs }

    /// `data` is a sequence of images: width, height, then ARGB pixels.
    init?(netWmIcon data: [UInt32]) {
        var best: (offset: Int, width: Int, height: Int)?
        var offset = 0
        while offset + 2 < data.count {
            let width = Int(data[offset])
            let height = Int(data[offset + 1])
            guard (1...4096).contains(width), (1...4096).contains(height) else { break }
            let pixels = offset + 2
            guard pixels + width * height <= data.count else { break }
            if Self.isBetter(min(width, height), than: best.map { min($0.width, $0.height) }) {
                best = (pixels, width, height)
            }
            offset = pixels + width * height
        }
        guard let best,
              let scaled = Self.scaled(data, offset: best.offset, width: best.width, height: best.height)
        else { return nil }
        surface = scaled
    }

    deinit { cairo_surface_destroy(surface) }

    /// The smallest image that is large enough, else the largest one.
    private static func isBetter(_ candidate: Int, than current: Int?) -> Bool {
        guard let current else { return true }
        if current >= pixelSize { return candidate >= pixelSize && candidate < current }
        return candidate > current
    }

    private static func scaled(_ data: [UInt32], offset: Int, width: Int, height: Int) -> OpaquePointer? {
        guard let source = image(width, height) else { return nil }
        defer { cairo_surface_destroy(source) }
        guard let bytes = cairo_image_surface_get_data(source) else { return nil }
        let stride = Int(cairo_image_surface_get_stride(source))
        for row in 0..<height {
            let line = UnsafeMutableRawPointer(bytes + row * stride).assumingMemoryBound(to: UInt32.self)
            for column in 0..<width {
                // Cairo wants premultiplied alpha.
                let pixel = data[offset + row * width + column]
                let alpha = pixel >> 24
                let red = ((pixel >> 16) & 0xFF) * alpha / 255
                let green = ((pixel >> 8) & 0xFF) * alpha / 255
                let blue = (pixel & 0xFF) * alpha / 255
                line[column] = alpha << 24 | red << 16 | green << 8 | blue
            }
        }
        cairo_surface_mark_dirty(source)

        let size = pixelSize
        guard let target = image(size, size) else { return nil }
        guard let context = cairo_create(target) else {
            cairo_surface_destroy(target)
            return nil
        }
        defer { cairo_destroy(context) }
        let scale = Double(size) / Double(max(width, height))
        cairo_translate(context, (Double(size) - Double(width) * scale) / 2,
                        (Double(size) - Double(height) * scale) / 2)
        cairo_scale(context, scale, scale)
        cairo_set_source_surface(context, source, 0, 0)
        cairo_pattern_set_filter(cairo_get_source(context), CAIRO_FILTER_BEST)
        cairo_paint(context)
        cairo_surface_flush(target)
        cairo_surface_set_device_scale(target, Double(DisplayScale.factor), Double(DisplayScale.factor))
        return target
    }

    private static func image(_ width: Int, _ height: Int) -> OpaquePointer? {
        guard let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, Int32(width), Int32(height)) else {
            return nil
        }
        guard cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS else {
            cairo_surface_destroy(surface)
            return nil
        }
        return surface
    }
}
