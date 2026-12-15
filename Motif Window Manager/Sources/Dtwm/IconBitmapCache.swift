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
    private var entries: [String: Entry] = [:]

    init(display: OpaquePointer, root: Window, bitmapDirectory: String?) {
        self.display = display
        self.root = root
        var directories: [String] = []
        if let bitmapDirectory, !bitmapDirectory.isEmpty { directories.append(bitmapDirectory) }
        directories.append("/usr/lib/X11/bitmaps")
        if let xbmLangPath = ProcessInfo.processInfo.environment["XBMLANGPATH"] {
            directories.append(contentsOf: xbmLangPath.split(separator: ":").map(String.init))
        }
        bitmapDirectories = directories
    }

    deinit {
        for entry in entries.values {
            XFreePixmap(display, entry.bitmap)
            if entry.mask != 0 { XFreePixmap(display, entry.mask) }
        }
    }

    func bitmap(named iconName: String?) -> (pixmap: Pixmap, mask: Pixmap, width: UInt32, height: UInt32)? {
        guard let iconName else { return nil }
        if let entry = entries[iconName] {
            return (entry.bitmap, entry.mask, entry.width, entry.height)
        }
        for path in candidatePaths(for: iconName) {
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
            entries[iconName] = Entry(bitmap: bitmap, mask: mask, width: width, height: height)
            return (bitmap, mask, width, height)
        }
        return nil
    }

    private func candidatePaths(for name: String) -> [String] {
        if name.hasPrefix("/") { return [name] }
        return bitmapDirectories.map { ($0 as NSString).appendingPathComponent(name) } + [name]
    }
}
