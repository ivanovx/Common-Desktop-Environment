import CX11
import MotifGraphics
import MotifX11
import CXpm
import Foundation

final class IconBitmapCache {
    private struct Entry {
        let bitmap: Pixmap
        let mask: Pixmap
        let width: UInt32
        let height: UInt32
        let depth: UInt32
        let allocatedPixels: [UInt]
    }

    private let display: OpaquePointer
    private let root: Window
    private let screen: Int32
    private let bitmapDirectories: [String]
    private let bitmapPathTemplates: [String]
    private var entries: [String: Entry] = [:]
    private var namesToPaths: [String: String] = [:]
    private var missingNames: Set<String> = []

    init(display: OpaquePointer, root: Window, screen: Int32, bitmapDirectory: String?) {
        self.display = display
        self.root = root
        self.screen = screen
        var directories: [String] = []
        if let bitmapDirectory {
            if !bitmapDirectory.isEmpty { directories.append(bitmapDirectory) }
        } else {
            directories.append("/usr/lib/X11/bitmaps")
        }
        var templates: [String] = []
        if let xbmLangPath = ProcessInfo.processInfo.environment["XBMLANGPATH"] {
            templates = xbmLangPath.split(separator: ":").map(String.init)
        }
        bitmapDirectories = directories
        bitmapPathTemplates = templates
    }

    deinit {
        for entry in entries.values {
            XFreePixmap(display, entry.bitmap)
            if entry.mask != 0 { XFreePixmap(display, entry.mask) }
            if !entry.allocatedPixels.isEmpty {
                var pixels = entry.allocatedPixels
                pixels.withUnsafeMutableBufferPointer { buffer in
                    guard let base = buffer.baseAddress else { return }
                    XFreeColors(display, XDefaultColormap(display, screen), base, Int32(buffer.count), 0)
                }
            }
        }
    }

    func bitmap(named iconName: String?) -> (
        pixmap: Pixmap, mask: Pixmap, width: UInt32, height: UInt32, depth: UInt32
    )? {
        guard let iconName else { return nil }
        if let path = namesToPaths[iconName], let entry = entries[path] {
            return (entry.bitmap, entry.mask, entry.width, entry.height, entry.depth)
        }
        // Remember misses: every repaint used to stat every candidate path
        // (and resolve symlinks) again for icons that do not exist.
        if missingNames.contains(iconName) { return nil }
        for path in candidatePaths(for: iconName) {
            guard FileManager.default.fileExists(atPath: path) else { continue }
            let canonicalPath = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
            if let entry = entries[canonicalPath] {
                namesToPaths[iconName] = canonicalPath
                return (entry.bitmap, entry.mask, entry.width, entry.height, entry.depth)
            }
            guard let entry = readImage(at: path) else { continue }
            entries[canonicalPath] = entry
            namesToPaths[iconName] = canonicalPath
            return (entry.bitmap, entry.mask, entry.width, entry.height, entry.depth)
        }
        missingNames.insert(iconName)
        return nil
    }

    private func readImage(at path: String) -> Entry? {
        var bitmap: Pixmap = 0
        var width: UInt32 = 0
        var height: UInt32 = 0
        var hotX: Int32 = 0
        var hotY: Int32 = 0
        let bitmapStatus = path.withCString {
            XReadBitmapFile(display, root, $0, &width, &height, &bitmap, &hotX, &hotY)
        }
        if bitmapStatus == 0 {
            return Entry(
                bitmap: bitmap, mask: 0, width: width, height: height, depth: 1,
                allocatedPixels: []
            )
        }
        if bitmap != 0 { XFreePixmap(display, bitmap) }

        var attributes = XpmAttributes()
        attributes.valuemask = UInt(XpmVisual | XpmColormap | XpmDepth | XpmReturnAllocPixels)
        attributes.visual = XDefaultVisual(display, screen)
        attributes.colormap = XDefaultColormap(display, screen)
        attributes.depth = UInt32(XDefaultDepth(display, screen))
        var pixmap: Pixmap = 0
        var mask: Pixmap = 0
        let status = path.withCString {
            XpmReadFileToPixmap(display, root, $0, &pixmap, &mask, &attributes)
        }
        defer { XpmFreeAttributes(&attributes) }
        guard status >= 0, pixmap != 0 else {
            if pixmap != 0 { XFreePixmap(display, pixmap) }
            if mask != 0 { XFreePixmap(display, mask) }
            return nil
        }
        if status != 0 {
            FileHandle.standardError.write(Data("dtwm: approximate colors used for icon \(path)\n".utf8))
        }
        let pixels: [UInt]
        if let allocated = attributes.alloc_pixels, attributes.nalloc_pixels > 0 {
            pixels = Array(UnsafeBufferPointer(start: allocated, count: Int(attributes.nalloc_pixels)))
        } else {
            pixels = []
        }
        return Entry(
            bitmap: pixmap, mask: mask, width: attributes.width, height: attributes.height,
            depth: UInt32(XDefaultDepth(display, screen)),
            allocatedPixels: pixels
        )
    }

    private func candidatePaths(for name: String) -> [String] {
        if name.hasPrefix("~/") {
            return imageVariants(FileManager.default.homeDirectoryForCurrentUser.path + name.dropFirst())
        }
        if name.hasPrefix("/") { return imageVariants(name) }
        var candidates = bitmapDirectories.map { ($0 as NSString).appendingPathComponent(name) }
        let environment = ProcessInfo.processInfo.environment
        let locale = ["LC_ALL", "LC_CTYPE", "LANG"].compactMap { environment[$0] }
            .first { !$0.isEmpty } ?? "C"
        let withoutModifier = locale.split(separator: "@", maxSplits: 1).first.map(String.init) ?? locale
        let languagePart = withoutModifier.split(separator: ".", maxSplits: 1).first
            .map(String.init) ?? withoutModifier
        let languageComponents = languagePart.split(separator: "_", maxSplits: 1).map(String.init)
        let codeset = withoutModifier.split(separator: ".", maxSplits: 1).dropFirst().first
            .map(String.init) ?? ""
        let substitutions: [Character: String] = [
            "B": name, "P": name, "N": "dtwm", "T": "bitmaps", "S": "",
            "L": locale, "l": languageComponents.first ?? "",
            "t": languageComponents.count > 1 ? languageComponents[1] : "",
            "c": codeset, "%": "%",
        ]
        for template in bitmapPathTemplates {
            let template = template.hasPrefix("~/")
                ? FileManager.default.homeDirectoryForCurrentUser.path + template.dropFirst()
                : template
            let expanded: String
            if template.contains("%") {
                var result = ""
                var index = template.startIndex
                while index < template.endIndex {
                    let character = template[index]
                    index = template.index(after: index)
                    if character == "%", index < template.endIndex {
                        let key = template[index]
                        index = template.index(after: index)
                        result += substitutions[key] ?? ""
                    } else {
                        result.append(character)
                    }
                }
                expanded = result
            } else {
                expanded = template
            }
            if !expanded.isEmpty { candidates.append(expanded) }
        }
        candidates.append(name)
        var seen: Set<String> = []
        return candidates.flatMap(imageVariants).filter { seen.insert($0).inserted }
    }

    private func imageVariants(_ path: String) -> [String] {
        guard (path as NSString).pathExtension.isEmpty else { return [path] }
        return [path, path + ".xpm", path + ".xbm"]
    }
}
