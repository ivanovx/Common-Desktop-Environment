import DtCreateCore
import Foundation
import MotifControls
import MotifDesktop

/// The icons of the program, loaded off the main thread.
final class IconShelf {
    let cache: DesktopIconCache
    /// The icon folders and their subfolders.
    let folders: [String]
    private let deliver: (@escaping () -> Void) -> Void
    private var waiting: [() -> Void] = []

    init(directories: [String], deliver: @escaping (@escaping () -> Void) -> Void) {
        folders = IconFiles.folders(in: directories)
        self.deliver = deliver
        cache = DesktopIconCache(edsIconDirectories: directories)
    }

    /// An icon chosen as a file is shown from the file, a name through the search path.
    func surface(_ icon: String, size: Int, loaded: @escaping () -> Void) -> OpaquePointer? {
        let key = Self.key(icon)
        if let surface = cache.surface(for: key, size: size) { return surface }
        cache.preload([key], sizes: [size], deliver: deliver, completion: loaded)
        return nil
    }

    static func key(_ icon: String) -> String {
        guard icon.hasPrefix("/") else { return icon + "|" + ActionDefinition.defaultIcon }
        let folder = (icon as NSString).deletingLastPathComponent
        let base = folder + "/" + IconFiles.baseName(icon)
        return [icon, base + ".m.pm", base + ".l.pm", base + ".svg", base + ".png"].joined(separator: "|")
    }

    /// The file of an icon, for the icon editor.
    func file(of icon: String) -> String? {
        if icon.hasPrefix("/") { return icon }
        for directory in folders {
            for suffix in [".m.pm", ".l.pm", ".t.pm", ".pm", ".m.bm", ".svg", ".png"] {
                let path = directory + "/" + icon + suffix
                if FileManager.default.fileExists(atPath: path) { return path }
            }
        }
        return nil
    }
}
