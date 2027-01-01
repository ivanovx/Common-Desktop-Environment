import CCairo
import EDSImages

/// Makes the Cairo surface of a decoded image. The caller owns it.
public enum ArgbSurface {
    /// `fill` gets each row, to be filled with premultiplied ARGB32 pixels.
    @inlinable
    public static func make(width: Int, height: Int,
                            fill: (_ row: Int, _ pixels: UnsafeMutablePointer<UInt32>) -> Void) -> OpaquePointer? {
        guard width > 0, height > 0,
              let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, Int32(width), Int32(height))
        else { return nil }
        guard let data = cairo_image_surface_get_data(surface) else {
            cairo_surface_destroy(surface)
            return nil
        }
        let stride = Int(cairo_image_surface_get_stride(surface))
        for row in 0..<height {
            fill(row, UnsafeMutableRawPointer(data + row * stride).assumingMemoryBound(to: UInt32.self))
        }
        cairo_surface_mark_dirty(surface)
        return surface
    }

    public static func make(_ image: RGBAImage) -> OpaquePointer? {
        image.pixels.withUnsafeBufferPointer { source in
            make(width: image.width, height: image.height) { row, pixels in
                for column in 0..<image.width { pixels[column] = source[row * image.width + column].premultiplied }
            }
        }
    }
}
