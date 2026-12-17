import CCairo
import DtPanelCore
import Foundation
import MotifTheme
#if canImport(Glibc)
import Glibc
#endif

/// How a wallpaper covers the screen.
public enum WallpaperMode: String, CaseIterable, Codable, Sendable {
    case fill, fit, stretch, center, tile

    public var title: String {
        switch self {
        case .fill: return "Fill"
        case .fit: return "Fit"
        case .stretch: return "Stretch"
        case .center: return "Center"
        case .tile: return "Tile"
        }
    }
}

/// Decodes pictures and renders wallpapers into Cairo image surfaces.
///
/// JPEG, WebP, PNG, SVG, ... go through gdk-pixbuf, loaded at run time, so
/// neither the build nor the window manager depends on it; without it PNG
/// and the CDE formats (XPM `.pm`, XBM `.bm`) still work. All functions are
/// thread-safe. The caller owns the returned surfaces.
public enum DesktopImage {
    public static let pictureExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "bmp", "webp", "svg", "tif", "tiff", "xpm", "pm", "bm",
    ]

    public static func isPicture(_ path: String) -> Bool {
        pictureExtensions.contains((path as NSString).pathExtension.lowercased())
    }

    /// Pixel size of the picture, when it can be told without decoding it.
    public static func size(of path: String) -> (width: Int, height: Int)? { Pixbuf.shared?.size(of: path) }

    /// A thumbnail that fits into `width` x `height`; never enlarged. CDE
    /// patterns are shown repeated, in shades of `tint`.
    public static func thumbnail(_ path: String, width: Int, height: Int, tint: RGBColor) -> OpaquePointer? {
        if isCDEPattern(path) { return tiled(path, width: width, height: height, tint: tint) }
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
        let picture = path.flatMap { load($0, mode: mode, width: width, height: height, tint: color) }
        defer { if let picture { cairo_surface_destroy(picture) } }
        return canvas(width, height) { context in
            cairo_set_source_rgb(context, color.red, color.green, color.blue)
            cairo_paint(context)
            guard let path, let picture else { return }
            let pictureWidth = Double(cairo_image_surface_get_width(picture))
            let pictureHeight = Double(cairo_image_surface_get_height(picture))
            if mode == .tile || isCDEPattern(path) {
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
        }
    }

    // MARK: Helpers

    /// CDE backdrops are small patterns meant to be repeated.
    static func isCDEPattern(_ path: String) -> Bool {
        ["pm", "bm"].contains((path as NSString).pathExtension.lowercased())
    }

    /// Decodes at about the size needed: JPEG skips most of the work then.
    private static func load(_ path: String, mode: WallpaperMode, width: Int, height: Int,
                             tint: RGBColor) -> OpaquePointer? {
        if isCDEPattern(path) { return pattern(path, tint: tint) }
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

    /// Backdrop files name palette roles instead of colours and decode to
    /// greys. As in CDE the palette colours them: middle grey becomes
    /// `tint`, darker and lighter greys its shadow and highlight.
    private static func pattern(_ path: String, tint: RGBColor) -> OpaquePointer? {
        guard var image = IconLocator(directories: []).load(path, resolution: .medium) else { return nil }
        func shade(_ level: Double, _ base: Double) -> UInt8 {
            let value = level < 0.5 ? base * (0.55 + 0.9 * level) : base + (1 - base) * (level - 0.5) * 0.7
            return UInt8(max(0, min(255, (value * 255).rounded())))
        }
        for index in image.pixels.indices {
            let pixel = image.pixels[index]
            let grey = pixel.r == pixel.g && pixel.g == pixel.b
            guard grey || pixel.a == 0 else { continue }
            let level = pixel.a == 0 ? 0.5 : Double(pixel.r) / 255
            image.pixels[index] = RGBA(r: shade(level, tint.red), g: shade(level, tint.green), b: shade(level, tint.blue))
        }
        return IconThemeResolver.surface(from: image)
    }

    private static func tiled(_ path: String, width: Int, height: Int, tint: RGBColor) -> OpaquePointer? {
        guard let tile = pattern(path, tint: tint) else { return nil }
        defer { cairo_surface_destroy(tile) }
        return canvas(width, height) { context in
            cairo_set_source_surface(context, tile, 0, 0)
            cairo_pattern_set_extend(cairo_get_source(context), CAIRO_EXTEND_REPEAT)
            cairo_paint(context)
        }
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

/// The few gdk-pixbuf entry points needed, resolved with dlopen.
private final class Pixbuf: @unchecked Sendable {
    static let shared = Pixbuf()

    private typealias Object = UnsafeMutableRawPointer
    private typealias FileInfo = @convention(c) (UnsafePointer<CChar>, UnsafeMutablePointer<Int32>,
                                                 UnsafeMutablePointer<Int32>) -> Object?
    private typealias LoadAtScale = @convention(c) (UnsafePointer<CChar>, Int32, Int32, Int32, Object?) -> Object?
    private typealias GetInt = @convention(c) (Object) -> Int32
    private typealias GetPixels = @convention(c) (Object) -> UnsafePointer<UInt8>?
    private typealias Unref = @convention(c) (Object) -> Void

    private let fileInfo: FileInfo
    private let loadAtScale: LoadAtScale
    private let width: GetInt, height: GetInt, stride: GetInt, channels: GetInt
    private let pixels: GetPixels
    private let unref: Unref

    private init?() {
        guard let library = dlopen("libgdk_pixbuf-2.0.so.0", RTLD_NOW | RTLD_GLOBAL) else { return nil }
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            dlsym(library, name).map { unsafeBitCast($0, to: type) }
        }
        guard let fileInfo = symbol("gdk_pixbuf_get_file_info", FileInfo.self),
              let loadAtScale = symbol("gdk_pixbuf_new_from_file_at_scale", LoadAtScale.self),
              let width = symbol("gdk_pixbuf_get_width", GetInt.self),
              let height = symbol("gdk_pixbuf_get_height", GetInt.self),
              let stride = symbol("gdk_pixbuf_get_rowstride", GetInt.self),
              let channels = symbol("gdk_pixbuf_get_n_channels", GetInt.self),
              let pixels = symbol("gdk_pixbuf_get_pixels", GetPixels.self),
              let unref = symbol("g_object_unref", Unref.self) else { return nil }
        self.fileInfo = fileInfo
        self.loadAtScale = loadAtScale
        self.width = width
        self.height = height
        self.stride = stride
        self.channels = channels
        self.pixels = pixels
        self.unref = unref
    }

    func size(of path: String) -> (width: Int, height: Int)? {
        var width: Int32 = 0
        var height: Int32 = 0
        guard fileInfo(path, &width, &height) != nil else { return nil }
        return (Int(width), Int(height))
    }

    func load(_ path: String, width targetWidth: Int, height targetHeight: Int) -> OpaquePointer? {
        guard let image = loadAtScale(path, Int32(targetWidth), Int32(targetHeight), 0, nil) else { return nil }
        defer { unref(image) }
        let columns = Int(width(image)), rows = Int(height(image))
        let sourceStride = Int(stride(image)), channelCount = Int(channels(image))
        guard channelCount >= 3, let source = pixels(image),
              let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, Int32(columns), Int32(rows)) else {
            return nil
        }
        guard let data = cairo_image_surface_get_data(surface) else {
            cairo_surface_destroy(surface)
            return nil
        }
        let targetStride = Int(cairo_image_surface_get_stride(surface))
        for row in 0..<rows {
            var input = source + row * sourceStride
            let output = UnsafeMutableRawPointer(data + row * targetStride).assumingMemoryBound(to: UInt32.self)
            for column in 0..<columns {
                let alpha = channelCount == 4 ? UInt32(input[3]) : 255
                if alpha == 255 {
                    output[column] = 0xFF00_0000 | UInt32(input[0]) << 16 | UInt32(input[1]) << 8 | UInt32(input[2])
                } else {
                    func premultiply(_ value: UInt8) -> UInt32 { (UInt32(value) * alpha + 127) / 255 }
                    output[column] = alpha << 24 | premultiply(input[0]) << 16 | premultiply(input[1]) << 8
                        | premultiply(input[2])
                }
                input += channelCount
            }
        }
        cairo_surface_mark_dirty(surface)
        return surface
    }
}
