import CX11
import Foundation

final class IconBitmapCache {
    private struct Entry {
        let bitmap: Pixmap
        let mask: Pixmap
        let width: UInt32
        let height: UInt32
    }

    private let display: OpaquePointer
    private let root: Window
    private let bitmapDirectories: [String]
    private let bitmapPathTemplates: [String]
    private var entries: [String: Entry] = [:]
    private var namesToPaths: [String: String] = [:]

    init(display: OpaquePointer, root: Window, bitmapDirectory: String?) {
        self.display = display
        self.root = root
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
        }
    }

    func bitmap(named iconName: String?) -> (pixmap: Pixmap, mask: Pixmap, width: UInt32, height: UInt32)? {
        guard let iconName else { return nil }
        if let path = namesToPaths[iconName], let entry = entries[path] {
            return (entry.bitmap, entry.mask, entry.width, entry.height)
        }
        for path in candidatePaths(for: iconName) {
            let canonicalPath = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
            if let entry = entries[canonicalPath] {
                namesToPaths[iconName] = canonicalPath
                return (entry.bitmap, entry.mask, entry.width, entry.height)
            }
            guard FileManager.default.fileExists(atPath: path) else { continue }
            var bitmap: Pixmap = 0
            let mask: Pixmap = 0
            var width: UInt32 = 0
            var height: UInt32 = 0
            var hotX: Int32 = 0
            var hotY: Int32 = 0
            let status = path.withCString {
                XReadBitmapFile(
                    display, root, $0, &width, &height, &bitmap, &hotX, &hotY
                )
            }
            guard status == 0 else {
                if bitmap != 0 { XFreePixmap(display, bitmap) }
                continue
            }
            entries[canonicalPath] = Entry(bitmap: bitmap, mask: mask, width: width, height: height)
            namesToPaths[iconName] = canonicalPath
            return (bitmap, mask, width, height)
        }
        return nil
    }

    private func candidatePaths(for name: String) -> [String] {
        if name.hasPrefix("~/") {
            return [FileManager.default.homeDirectoryForCurrentUser.path + name.dropFirst()]
        }
        if name.hasPrefix("/") { return [name] }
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
        return candidates.filter { seen.insert($0).inserted }
    }
}
