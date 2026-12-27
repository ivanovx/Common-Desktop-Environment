import CDEImages
import Foundation

/// Finds an icon by its CDE name. SVG icons come first: the freedesktop names
/// of `IconNames` and the name itself, in the icon directories and then in the
/// system theme. The old bitmaps follow, as `Fpterm.l.pm`, `Fpterm.m.pm`...
/// by size: `.l` (48x48), `.m` (32x32), `.s` (24x24), `.t` (16x16); `.pm`
/// (XPM) before `.bm` (XBM). Monochrome `-symbolic` icons are the last resort.
public struct IconLocator: Sendable {
    public var directories: [String]
    public init(directories: [String]) { self.directories = directories }

    public static func sizeSuffixes(for resolution: PanelResolution) -> [String] {
        switch resolution {
        case .high, .matchDisplay: return ["l", "m", "s", "t"]
        case .medium: return ["m", "s", "l", "t"]
        case .low: return ["s", "t", "m", "l"]
        }
    }

    public func path(for name: String, resolution: PanelResolution) -> String? {
        let fm = FileManager.default
        if name.hasPrefix("/") { return fm.fileExists(atPath: name) ? name : nil }
        let names = IconNames.candidates(for: name)
        let svgDirectories = directories + SVGIconIndex.systemDirectories
        for candidate in names {
            for dir in svgDirectories {
                if let path = SVGIconIndex.shared.path(of: candidate, in: dir) { return path }
            }
        }
        var bitmaps: [String] = []
        for suffix in Self.sizeSuffixes(for: resolution) {
            bitmaps += ["\(name).\(suffix).pm", "\(name).\(suffix).bm"]
        }
        bitmaps += ["\(name).pm", "\(name).bm", name]
        for dir in directories {
            for c in bitmaps {
                let p = (dir as NSString).appendingPathComponent(c)
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: p, isDirectory: &isDir), !isDir.boolValue { return p }
            }
        }
        for candidate in names {
            for dir in directories {
                if let path = SVGIconIndex.shared.path(of: candidate + "-symbolic", in: dir) { return path }
            }
        }
        return nil
    }

    public func load(_ name: String, resolution: PanelResolution) -> RGBAImage? {
        guard let p = path(for: name, resolution: resolution) else { return nil }
        if p.lowercased().hasSuffix(".svg") { return Self.decodeSVG(p) }
        guard let data = FileManager.default.contents(atPath: p) else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        if p.hasSuffix(".bm") { return XbmDecoder.decode(text) }
        return XpmDecoder.decode(text) ?? XbmDecoder.decode(text)
    }

    private static func decodeSVG(_ path: String, size: Int = 128) -> RGBAImage? {
        var argb = [UInt32](repeating: 0, count: size * size)
        let rendered = argb.withUnsafeMutableBufferPointer { buffer in
            cachedSVG(path, Int32(size), Int32(size), buffer.baseAddress, buffer.count)
        }
        guard rendered != 0 else { return nil }
        return RGBAImage(width: size, height: size, pixels: argb.map(RGBA.init(premultiplied:)))
    }
}
