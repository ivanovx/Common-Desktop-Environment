import CDESystemPaths
import CDEWork
import CCairo
import DtPanelCore
import MotifGraphics
import MotifX11
import Foundation

/// Which icons to keep: the least recently used go first once all of them
/// take more than `limit` bytes. Those used in the last seconds stay, so a
/// window full of icons cannot push out what it is showing.
struct IconBudget {
    struct Entry {
        let bytes: Int
        var used: UInt64
    }
    let limit: Int
    private(set) var entries: [String: Entry] = [:]
    private(set) var total = 0
    static let grace: UInt64 = 5_000_000_000

    init(limit: Int) { self.limit = limit }

    mutating func touch(_ key: String, now: UInt64) { entries[key]?.used = now }

    /// Adds `key` and returns the keys to drop.
    mutating func add(_ key: String, bytes: Int, now: UInt64) -> [String] {
        if let old = entries.updateValue(Entry(bytes: bytes, used: now), forKey: key) { total -= old.bytes }
        total += bytes
        guard total > limit else { return [] }
        var dropped: [String] = []
        for (key, entry) in entries.sorted(by: { $0.value.used < $1.value.used }) {
            guard total > limit, now &- entry.used > Self.grace else { break }
            entries[key] = nil
            total -= entry.bytes
            dropped.append(key)
        }
        return dropped
    }
}

/// Icons for menus and panels as ready-to-paint Cairo image surfaces.
///
/// Lookup and decoding (directory walks, SVG rendering, PNG/XPM decoding,
/// scaling) run on worker threads, several icons in parallel; only the
/// finished surfaces are handed to the main thread, so opening a menu never
/// waits for the disk. A key may list fallbacks: "Dtterm|utilities-terminal".
public final class DesktopIconCache {
    private var surfaces: [String: OpaquePointer] = [:]
    private var budget = IconBudget(limit: 8 << 20)
    private var pending = Set<String>()
    /// Found nowhere: looking again at every repaint would never end.
    private var missing = Set<String>()
    private let resolver: IconThemeResolver
    private let queue = DispatchQueue(label: "cde.icons", qos: .utility)

    public init(cdeIconDirectories: [String]) {
        resolver = IconThemeResolver(cdeIconDirectories: cdeIconDirectories)
    }

    deinit {
        for surface in surfaces.values { cairo_surface_destroy(surface) }
    }

    /// Decodes the icon file at `path` (SVG, PNG, XPM, XBM) now, scaled to
    /// `size`×`size` logical pixels. The caller owns the surface.
    public static func decode(_ path: String, size: Int) -> OpaquePointer? {
        IconThemeResolver.decode(path, size: size)
    }

    /// The decoded icon for `key` at `size`, or nil while it is not loaded.
    public func surface(for key: String, size: Int) -> OpaquePointer? {
        let key = Self.cacheKey(key, size)
        guard let surface = surfaces[key] else { return nil }
        budget.touch(key, now: MonotonicClock.now())
        return surface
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
                guard surfaces[cacheKey] == nil, !missing.contains(cacheKey), pending.insert(cacheKey).inserted else { continue }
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
            BackgroundWork.parallel(jobs.count) { index in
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
                    if let surface { self.keep(surface, as: cacheKey) } else { self.missing.insert(cacheKey) }
                }
                // The decoders' scratch memory is free now: give it back.
                ProcessMemory.trim()
                completion()
            }
        }
    }

    private func keep(_ surface: OpaquePointer, as key: String) {
        if let old = surfaces.updateValue(surface, forKey: key) { cairo_surface_destroy(old) }
        let bytes = Int(cairo_image_surface_get_stride(surface)) * Int(cairo_image_surface_get_height(surface))
        for dropped in budget.add(key, bytes: bytes, now: MonotonicClock.now()) {
            surfaces.removeValue(forKey: dropped).map(cairo_surface_destroy)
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
        let size = DisplayScale.physical(size)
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
        for directory in SystemPaths.current.pixmaps {
            for ext in ["png", "svg", "xpm"] {
                let candidate = "\(directory)/\(base).\(ext)"
                if fileManager.fileExists(atPath: candidate) { return candidate }
            }
        }
        // Monochrome symbolic icons are the last resort.
        return IconLocator(directories: cdeIconDirectories).path(for: base, resolution: resolution)
    }

    /// Decodes `path` and scales it once to `size`×`size` with a good filter,
    /// so painting is a plain copy.
    static func decode(_ path: String, size: Int) -> OpaquePointer? {
        if path.lowercased().hasSuffix(".svg") { return drawing(path, size: size) }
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
        let logicalSize = size, size = DisplayScale.physical(logicalSize)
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
        cairo_surface_set_device_scale(target, Double(DisplayScale.factor), Double(DisplayScale.factor))
        return target
    }

    /// An SVG file drawn at its final size, straight into the surface.
    private static func drawing(_ path: String, size: Int) -> OpaquePointer? {
        let physical = Int32(DisplayScale.physical(size))
        guard physical > 0, let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, physical, physical) else { return nil }
        // Rows of ARGB32 have no padding, so the pixels are one block.
        guard cairo_image_surface_get_stride(surface) == physical * 4,
              let data = cairo_image_surface_get_data(surface) else {
            cairo_surface_destroy(surface)
            return nil
        }
        let count = Int(physical) * Int(physical)
        let drawn = data.withMemoryRebound(to: UInt32.self, capacity: count) {
            cachedSVG(path, physical, physical, $0, count)
        }
        guard drawn != 0 else {
            cairo_surface_destroy(surface)
            return nil
        }
        cairo_surface_mark_dirty(surface)
        cairo_surface_set_device_scale(surface, Double(DisplayScale.factor), Double(DisplayScale.factor))
        return surface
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
