import CCairo
import EDSImages
import DtwmCore
import Foundation
import MotifControls
import MotifGraphics
import MotifX11

/// The `image-data` hint: raw RGB or RGBA rows.
struct NotificationImage: Sendable {
    let width: Int
    let height: Int
    let stride: Int
    let channels: Int
    let bytes: [UInt8]

    init?(width: Int, height: Int, stride: Int, channels: Int, bits: Int, bytes: [UInt8]) {
        guard bits == 8, channels == 3 || channels == 4, (1...1024).contains(width), (1...1024).contains(height),
              stride >= width * channels, stride <= 1 << 16, bytes.count >= stride * (height - 1) + width * channels else { return nil }
        (self.width, self.height, self.stride, self.channels, self.bytes) = (width, height, stride, channels, bytes)
    }

    /// Scaled to fit `size`; the caller owns the surface.
    func surface(size: Int) -> OpaquePointer? {
        let full = bytes.withUnsafeBufferPointer { source in
            ArgbSurface.make(width: width, height: height) { y, line in
                for x in 0..<width {
                    let at = y * stride + x * channels
                    line[x] = RGBA(r: source[at], g: source[at + 1], b: source[at + 2],
                                   a: channels == 4 ? source[at + 3] : 255).premultiplied
                }
            }
        }
        guard let full else { return nil }
        defer { cairo_surface_destroy(full) }
        let scale = min(1, Double(DisplayScale.physical(size)) / Double(max(width, height)))
        let result = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, Int32(max(1, (Double(width) * scale).rounded())),
                                                Int32(max(1, (Double(height) * scale).rounded())))
        guard let context = cairo_create(result) else { return result }
        cairo_scale(context, scale, scale)
        cairo_set_source_surface(context, full, 0, 0)
        cairo_paint(context)
        cairo_destroy(context)
        cairo_surface_set_device_scale(result, Double(DisplayScale.factor), Double(DisplayScale.factor))
        return result
    }
}
