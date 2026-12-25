import CCairo
import DtPanelCore
import MotifGraphics
import Foundation

/// Icons for menus and panels as ready-to-paint Cairo image surfaces.
///
/// Lookup and decoding (directory walks, SVG rendering, PNG/XPM decoding,
/// scaling) run on worker threads, several icons in parallel; only the
/// finished surfaces are handed to the main thread, so opening a menu never
/// waits for the disk. A key may list fallbacks: "Dtterm|utilities-terminal".
public final class DesktopIconCache {
    private var surfaces: [String: OpaquePointer] = [:]
    private var pending = Set<String>()
    private let resolver: IconThemeResolver
    private let queue = DispatchQueue(label: "cde.icons", qos: .utility)

    public init(cdeIconDirectories: [String]) {
        resolver = IconThemeResolver(cdeIconDirectories: cdeIconDirectories)
    }

    deinit {
        for surface in surfaces.values { cairo_surface_destroy(surface) }
    }

    /// Decodes the icon file at `path` (SVG, PNG, XPM, XBM) now, scaled to
    /// `size`×`size`. The caller owns the surface.
    public static func decode(_ path: String, size: Int) -> OpaquePointer? {
        IconThemeResolver.decode(path, size: size)
    }

    /// The decoded icon for `key` at `size`, or nil while it is not loaded.
    public func surface(for key: String, size: Int) -> OpaquePointer? {
        surfaces[Self.cacheKey(key, size)]
    }

    /// Decodes the missing icons off the main thread. `deliver` must run its
    /// closure on the main thread (e.g. MainThreadMailbox.post); `completion`
    /// then runs there once the new icons are in the cache.
    public func preload(_ keys: [String], sizes: [Int], deliver: @escaping (@escaping () -> Void) -> Void,
                        completion: @escaping () -> Void) {
        var wanted: [(key: String, size: Int)] = []
        for key in Set(keys) {
            for size in sizes {
                let cacheKey = Self.cacheKey(key, size)
                guard surfaces[cacheKey] == nil, pending.insert(cacheKey).inserted else { continue }
                wanted.append((key, size))
            }
        }
        guard !wanted.isEmpty else { return }
        let resolver = resolver
        let jobs = wanted // fixed from here on: workers only read it
        queue.async { [weak self] in
            // Each worker writes only its own slot.
            nonisolated(unsafe) let results = UnsafeMutableBufferPointer<OpaquePointer?>.allocate(capacity: jobs.count)
            results.initialize(repeating: nil)
            DispatchQueue.concurrentPerform(iterations: jobs.count) { index in
                results[index] = resolver.surface(for: jobs[index].key, size: jobs[index].size)
            }
            let loaded = Array(results)
            results.deallocate()
            deliver { [weak self] in
                guard let self else {
                    loaded.forEach { $0.map(cairo_surface_destroy) }
                    return
                }
                for (job, surface) in zip(jobs, loaded) {
                    let cacheKey = Self.cacheKey(job.key, job.size)
                    self.pending.remove(cacheKey)
                    if let surface { self.surfaces[cacheKey] = surface }
                }
                // The decoders' scratch memory is free now: give it back.
                ProcessMemory.trim()
                completion()
            }
        }
    }

    private static func cacheKey(_ key: String, _ size: Int) -> String { "\(key)@\(size)" }
}

/// Finds and decodes one icon. Stateless and thread-safe.
struct IconThemeResolver: Sendable {
    let cdeIconDirectories: [String]

    private static let themes = ["hicolor", "Adwaita"]
    private static let smallSizes = ["24x24", "22x22", "32x32", "48x48", "16x16", "64x64",
                                     "scalable", "128x128", "256x256"]
    /// Desktop-sized icons: never enlarge a 16 px bitmap when a drawing exists.
    private static let largeSizes = ["48x48", "scalable", "64x64", "128x128", "256x256",
                                     "32x32", "24x24", "22x22", "16x16"]
    private static let contexts = ["apps", "categories", "places", "devices", "mimetypes", "legacy",
                                   "status", "actions"]

    func surface(for key: String, size: Int) -> OpaquePointer? {
        for name in key.split(separator: "|").map(String.init) where !name.isEmpty {
            if let path = path(for: name, size: size), let surface = Self.decode(path, size: size) {
                return surface
            }
        }
        return nil
    }

    private func path(for name: String, size: Int) -> String? {
        let fileManager = FileManager.default
        if name.hasPrefix("/") { return fileManager.fileExists(atPath: name) ? name : nil }
        // Desktop files sometimes name the file ("foo.png") instead of the icon.
        let base = (name as NSString).deletingPathExtension
        let resolution: PanelResolution = size >= 28 ? .medium : .low
        if let path = IconLocator(directories: cdeIconDirectories).path(for: base, resolution: resolution),
           !path.hasSuffix("-symbolic.svg") {
            return path
        }
        for root in ["\(NSHomeDirectory())/.local/share/icons", "/usr/local/share/icons", "/usr/share/icons"] {
            for theme in Self.themes {
                for sizeDirectory in size > 24 ? Self.largeSizes : Self.smallSizes {
                    for context in Self.contexts {
                        let directory = "\(root)/\(theme)/\(sizeDirectory)/\(context)"
                        for ext in sizeDirectory == "scalable" ? ["svg"] : ["png"] {
                            let candidate = "\(directory)/\(base).\(ext)"
                            if fileManager.fileExists(atPath: candidate) { return candidate }
                        }
                    }
                }
            }
        }
        for ext in ["png", "svg", "xpm"] {
            let candidate = "/usr/share/pixmaps/\(base).\(ext)"
            if fileManager.fileExists(atPath: candidate) { return candidate }
        }
        // Monochrome symbolic icons are the last resort.
        return IconLocator(directories: cdeIconDirectories).path(for: base, resolution: resolution)
    }

    /// Decodes `path` and scales it once to `size`×`size` with a good filter,
    /// so painting is a plain copy.
    static func decode(_ path: String, size: Int) -> OpaquePointer? {
        var source: OpaquePointer?
        if path.lowercased().hasSuffix(".png") {
            source = path.withCString { cairo_image_surface_create_from_png($0) }
            if let png = source, cairo_surface_status(png) != CAIRO_STATUS_SUCCESS {
                cairo_surface_destroy(png)
                source = nil
            }
        } else if let image = IconLocator(directories: []).load(path, resolution: .medium) {
            source = surface(from: image)
        }
        guard let source else { return nil }
        defer { cairo_surface_destroy(source) }
        let width = Double(cairo_image_surface_get_width(source))
        let height = Double(cairo_image_surface_get_height(source))
        guard width > 0, height > 0,
              let target = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, Int32(size), Int32(size)) else {
            return nil
        }
        if let context = cairo_create(target) {
            let scale = min(Double(size) / width, Double(size) / height)
            cairo_translate(context, (Double(size) - width * scale) / 2, (Double(size) - height * scale) / 2)
            cairo_scale(context, scale, scale)
            cairo_set_source_surface(context, source, 0, 0)
            cairo_pattern_set_filter(cairo_get_source(context), CAIRO_FILTER_BEST)
            cairo_paint(context)
            cairo_destroy(context)
        }
        cairo_surface_flush(target)
        return target
    }

    /// Straight-alpha RGBA to Cairo's premultiplied ARGB32.
    static func surface(from image: RGBAImage) -> OpaquePointer? {
        guard image.width > 0, image.height > 0,
              let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, Int32(image.width),
                                                       Int32(image.height)) else { return nil }
        cairo_surface_flush(surface)
        guard let data = cairo_image_surface_get_data(surface) else {
            cairo_surface_destroy(surface)
            return nil
        }
        let stride = Int(cairo_image_surface_get_stride(surface))
        for row in 0..<image.height {
            let line = UnsafeMutableRawPointer(data + row * stride).assumingMemoryBound(to: UInt32.self)
            for column in 0..<image.width {
                let pixel = image.pixels[row * image.width + column]
                let alpha = UInt32(pixel.a)
                func premultiply(_ value: UInt8) -> UInt32 { (UInt32(value) * alpha + 127) / 255 }
                line[column] = alpha << 24 | premultiply(pixel.r) << 16 | premultiply(pixel.g) << 8
                    | premultiply(pixel.b)
            }
        }
        cairo_surface_mark_dirty(surface)
        return surface
    }
}
