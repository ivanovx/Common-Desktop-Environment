import Foundation

/// The SVG icons by name, per icon directory: `<dir>/<context>/<name>.svg`
/// (installed from assets/icons) and `<dir>/<name>.svg`. Built once per
/// directory, so a lookup does not list the directories again.
final class SVGIconIndex: @unchecked Sendable {
    static let shared = SVGIconIndex()
    private let lock = NSLock()
    private var indexes: [String: [String: String]] = [:]

    /// The applications' own icons in the system theme.
    static let systemDirectories = [
        "/usr/share/icons/hicolor/scalable/apps", "/usr/local/share/icons/hicolor/scalable/apps",
    ]

    func path(of name: String, in directory: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        if indexes[directory] == nil { indexes[directory] = Self.scan(directory) }
        return indexes[directory]?[name]
    }

    private static func scan(_ directory: String) -> [String: String] {
        let fm = FileManager.default
        var index: [String: String] = [:]
        func add(_ folder: String) {
            for file in (try? fm.contentsOfDirectory(atPath: folder))?.sorted() ?? []
            where file.hasSuffix(".svg") {
                let name = String(file.dropLast(4))
                if index[name] == nil { index[name] = folder + "/" + file }
            }
        }
        add(directory)
        for context in (try? fm.contentsOfDirectory(atPath: directory))?.sorted() ?? [] {
            var isDirectory: ObjCBool = false
            let folder = directory + "/" + context
            if fm.fileExists(atPath: folder, isDirectory: &isDirectory), isDirectory.boolValue { add(folder) }
        }
        return index
    }
}
