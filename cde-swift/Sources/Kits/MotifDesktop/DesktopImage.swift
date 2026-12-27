import CCairo
import Foundation
import MotifTheme
import MotifX11
#if canImport(Glibc)
import Glibc
#endif

/// Decodes pictures and renders wallpapers into Cairo image surfaces.
///
/// JPEG, WebP, PNG, SVG, ... go through gdk-pixbuf, loaded at run time, so
/// neither the build nor the window manager depends on it; without it PNG
/// still works. All functions are thread-safe. The caller owns the returned
/// surfaces; they have the pixels of the screen and its device scale, while
/// the sizes passed in are logical.
public enum DesktopImage {
    public static let pictureExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "bmp", "webp", "svg", "tif", "tiff", "xpm",
    ]

    public static func isPicture(_ path: String) -> Bool {
        pictureExtensions.contains((path as NSString).pathExtension.lowercased())
    }

    /// Pixel size of the picture, when it can be told without decoding it.
    public static func size(of path: String) -> (width: Int, height: Int)? { Pixbuf.shared?.size(of: path) }

    /// A thumbnail that fits into `width` x `height`; never enlarged.
    public static func thumbnail(_ path: String, width: Int, height: Int) -> OpaquePointer? {
        scaled(makeThumbnail(path, width: DisplayScale.physical(width), height: DisplayScale.physical(height)))
    }

    private static func scaled(_ surface: OpaquePointer?) -> OpaquePointer? {
        guard let surface else { return nil }
        cairo_surface_set_device_scale(surface, Double(DisplayScale.factor), Double(DisplayScale.factor))
        return surface
    }

    private static func makeThumbnail(_ path: String, width: Int, height: Int) -> OpaquePointer? {
        if let pixbuf = Pixbuf.shared, let size = pixbuf.size(of: path), size.width > 0, size.height > 0 {
            let scale = min(1, min(Double(width) / Double(size.width), Double(height) / Double(size.height)))
            return pixbuf.load(path, width: max(1, Int(Double(size.width) * scale)),
                               height: max(1, Int(Double(size.height) * scale)))
        }
        guard let source = cairoPNG(path) else { return nil }
        defer { cairo_surface_destroy(source) }
        let sourceWidth = Double(cairo_image_surface_get_width(source))
        let sourceHeight = Double(cairo_image_surface_get_height(source))
        let scale = min(1, min(Double(width) / sourceWidth, Double(height) / sourceHeight))
        return canvas(max(1, Int(sourceWidth * scale)), max(1, Int(sourceHeight * scale))) { context in
            paint(source, context, x: 0, y: 0, scaleX: scale, scaleY: scale)
        }
    }

    /// A complete `width` x `height` background: `path` over `color`.
    public static func wallpaper(_ path: String?, mode: WallpaperMode, color: RGBColor,
                                 width: Int, height: Int) -> OpaquePointer? {
        let width = DisplayScale.physical(width), height = DisplayScale.physical(height)
        let picture = path.flatMap { load($0, mode: mode, width: width, height: height) }
        defer { if let picture { cairo_surface_destroy(picture) } }
        return scaled(canvas(width, height) { context in
            cairo_set_source_rgb(context, color.red, color.green, color.blue)
            cairo_paint(context)
            guard let picture else { return }
            let pictureWidth = Double(cairo_image_surface_get_width(picture))
            let pictureHeight = Double(cairo_image_surface_get_height(picture))
            if mode == .tile {
                cairo_set_source_surface(context, picture, 0, 0)
                cairo_pattern_set_extend(cairo_get_source(context), CAIRO_EXTEND_REPEAT)
                cairo_paint(context)
                return
            }
            let horizontal = Double(width) / pictureWidth
            let vertical = Double(height) / pictureHeight
            var scaleX = 1.0, scaleY = 1.0
            switch mode {
            case .fill: scaleX = max(horizontal, vertical); scaleY = scaleX
            case .fit: scaleX = min(horizontal, vertical); scaleY = scaleX
            case .stretch: scaleX = horizontal; scaleY = vertical
            case .center, .tile: break
            }
            paint(picture, context, x: ((Double(width) - pictureWidth * scaleX) / 2).rounded(),
                  y: ((Double(height) - pictureHeight * scaleY) / 2).rounded(), scaleX: scaleX, scaleY: scaleY)
        })
    }

    // MARK: Helpers

    /// Decodes at about the size needed: JPEG skips most of the work then.
    private static func load(_ path: String, mode: WallpaperMode, width: Int, height: Int) -> OpaquePointer? {
        if let pixbuf = Pixbuf.shared, let size = pixbuf.size(of: path), size.width > 0, size.height > 0 {
            let horizontal = Double(width) / Double(size.width)
            let vertical = Double(height) / Double(size.height)
            var target = size
            switch mode {
            case .fill, .fit:
                let scale = mode == .fill ? max(horizontal, vertical) : min(horizontal, vertical)
                target = (Int((Double(size.width) * scale).rounded(.up)), Int((Double(size.height) * scale).rounded(.up)))
            case .stretch: target = (width, height)
            case .center, .tile: break
            }
            // A bogus size in a broken header must not exhaust the memory.
            guard target.width > 0, target.height > 0, target.width <= 32_768, target.height <= 32_768,
                  target.width * target.height <= 1 << 28 else { return nil }
            return pixbuf.load(path, width: target.width, height: target.height)
        }
        return cairoPNG(path)
    }

    private static func cairoPNG(_ path: String) -> OpaquePointer? {
        guard let surface = path.withCString({ cairo_image_surface_create_from_png($0) }) else { return nil }
        guard cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS,
              cairo_image_surface_get_width(surface) > 0, cairo_image_surface_get_height(surface) > 0 else {
            cairo_surface_destroy(surface)
            return nil
        }
        return surface
    }

    private static func paint(_ surface: OpaquePointer, _ context: OpaquePointer, x: Double, y: Double,
                              scaleX: Double, scaleY: Double) {
        cairo_save(context)
        cairo_translate(context, x, y)
        // Pictures decoded to size are off by a fraction of a pixel at most;
        // resampling them again would only blur.
        if abs(scaleX - 1) > 0.002 || abs(scaleY - 1) > 0.002 { cairo_scale(context, scaleX, scaleY) }
        cairo_set_source_surface(context, surface, 0, 0)
        cairo_pattern_set_filter(cairo_get_source(context), CAIRO_FILTER_GOOD)
        cairo_paint(context)
        cairo_restore(context)
    }

    private static func canvas(_ width: Int, _ height: Int, _ body: (OpaquePointer) -> Void) -> OpaquePointer? {
        guard width > 0, height > 0,
              let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, Int32(width), Int32(height)) else {
            return nil
        }
        guard cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS, let context = cairo_create(surface) else {
            cairo_surface_destroy(surface)
            return nil
        }
        body(context)
        cairo_destroy(context)
        cairo_surface_flush(surface)
        return surface
    }
}
