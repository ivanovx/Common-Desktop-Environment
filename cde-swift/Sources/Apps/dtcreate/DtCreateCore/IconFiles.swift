import CDEText
import Foundation

/// The icon files of an action or a datatype: names such as Dtactn.m.pm,
/// the folders that hold them, and the copies in ~/.dt/icons.
public enum IconFiles {
    /// Large, medium and tiny for an action; medium and tiny for a datatype.
    public static let actionSizes = ["l", "m", "t"], datatypeSizes = ["m", "t"]
    static let types = ["pm", "bm", "png", "svg", "xpm"]
    static let allSizes = ["l", "m", "s", "t"]

    /// The folders of XMICONSEARCHPATH, or `defaults` without it (`GetIconSearchPathList`).
    public static func directories(searchPath: String?, defaults: [String]) -> [String] {
        guard let searchPath, !searchPath.isEmpty else { return defaults }
        var result: [String] = []
        for entry in searchPath.split(separator: ":") {
            guard let marker = entry.range(of: "/%B") else { continue }
            var directory = String(entry[..<marker.lowerBound])
            if directory.contains("%L") { directory = directory.replacingOccurrences(of: "%L", with: "C") }
            if !result.contains(directory) { result.append(directory) }
        }
        return result.isEmpty ? defaults : result
    }

    /// Each folder, then those of its subfolders that hold icons: the icons
    /// of the desktop are in `<folder>/<context>/<name>.svg`.
    public static func folders(in directories: [String]) -> [String] {
        let files = FileManager.default
        return directories.flatMap { directory in
            [directory] + ((try? files.contentsOfDirectory(atPath: directory)) ?? []).sorted().map { directory + "/" + $0 }
                .filter { !names(in: (try? files.contentsOfDirectory(atPath: $0)) ?? []).isEmpty }
        }
    }

    /// "Dtactn" for "Dtactn.m.pm", "Dtactn.t_m.bm" or "Dtactn.svg".
    public static func baseName(_ file: String) -> String {
        var name = (file as NSString).lastPathComponent
        if let dot = name.lastIndex(of: "."), types.contains(String(name[name.index(after: dot)...]).lowercased()) {
            name = String(name[..<dot])
        }
        if name.hasSuffix("_m") { name.removeLast(2) }
        if let dot = name.lastIndex(of: "."), allSizes.contains(String(name[name.index(after: dot)...])) {
            name = String(name[..<dot])
        }
        return name
    }

    /// The icon names in a folder, each once.
    public static func names(in files: [String]) -> [String] {
        var seen = Set<String>(), result: [String] = []
        for file in files {
            let ext = (file as NSString).pathExtension.lowercased()
            guard types.contains(ext) else { continue }
            let name = baseName(file)
            if !name.isEmpty, seen.insert(name).inserted { result.append(name) }
        }
        return result.sorted(by: NameOrder.precedes)
    }

    /// What ICON says for an icon chosen as `path` (a name or a file): a
    /// name when the file is in one of `directories`, else nil, and the
    /// files must be copied.
    public static func iconName(for path: String, directories: [String]) -> String? {
        guard path.contains("/") else { return path }
        let folder = ((path as NSString).deletingLastPathComponent as NSString).standardizingPath
        return directories.contains { ($0 as NSString).standardizingPath == folder } ? baseName(path) : nil
    }

    /// The copies that put the icon `path` into `target` as `newName`
    /// (`CopyFilesFromWid`, `CopyIconFiles`): every size and type of the
    /// icon that exists, the masks of the bitmaps too.
    public static func copies(of path: String, as newName: String, into target: String, sizes: [String],
                              exists: (String) -> Bool) -> [(from: String, to: String)] {
        let folder = (path as NSString).deletingLastPathComponent, base = baseName(path)
        let stem = (folder as NSString).appendingPathComponent(base)
        let destination = (target as NSString).appendingPathComponent(newName)
        var result: [(String, String)] = []
        for size in sizes {
            for suffix in [".\(size).pm", ".\(size).bm", ".\(size)_m.bm", ".\(size).png", ".\(size).xpm"] where exists(stem + suffix) {
                result.append((stem + suffix, destination + suffix))
            }
        }
        // A drawing serves every size.
        for suffix in [".svg", ".png"] where exists(stem + suffix) {
            result.append((stem + suffix, destination + suffix))
        }
        if result.isEmpty, exists(path) {
            let ext = (path as NSString).pathExtension
            result.append((path, destination + (ext.isEmpty ? "" : "." + ext)))
        }
        return result
    }
}
