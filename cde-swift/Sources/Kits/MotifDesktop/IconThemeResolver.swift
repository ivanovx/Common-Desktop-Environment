import CDESystemPaths
import CCairo
import DtPanelCore
import MotifGraphics
import MotifX11
import Foundation

/// Finds and decodes one icon. Stateless and thread-safe.
struct IconThemeResolver: Sendable {
    let cdeIconDirectories: [String]

    private static let fileExtensions = [".png", ".svg", ".xpm"]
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
        // "org.gnome.Calculator" has no extension.
        let base = Self.fileExtensions.first(where: name.hasSuffix).map { String(name.dropLast($0.count)) } ?? name
        let size = DisplayScale.physical(size)
        let resolution: PanelResolution = size >= 28 ? .medium : .low
        let locator = IconLocator(directories: cdeIconDirectories)
        if let path = locator.ownPath(for: base) { return path }
        if let path = themePath(for: base, size: size) { return path }
        // The icon of the kind of application, the old bitmaps; monochrome
        // symbolic icons are the last resort.
        return locator.path(for: base, resolution: resolution)
    }

    /// In the icon themes of the system and /usr/share/pixmaps.
    private func themePath(for base: String, size: Int) -> String? {
        let fileManager = FileManager.default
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
        return nil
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
            source = ArgbSurface.make(image)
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
}
