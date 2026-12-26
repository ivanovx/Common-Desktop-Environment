// Which application opens a type of file (the mime-apps specification):
// mimeapps.list of the user and the system, then the MimeType lines of the
// applications, indexed in applications/mimeinfo.cache.

import Foundation

public struct MimeApplications: Sendable {
    private struct Associations: Sendable {
        var defaults: [String: String]
        var added: [String: String]
        var removed: [String: String]
    }

    private var lists: [Associations] = []
    private var caches: [[String: String]] = []
    private let directories: BaseDirectories
    private let path: String?

    public init(directories: BaseDirectories = BaseDirectories(), desktops: [String] = ["CDE"],
                path: String? = ProcessInfo.processInfo.environment["PATH"]) {
        self.directories = directories
        self.path = path
        func text(_ path: String) -> String? {
            FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) }
        }
        let names = desktops.map { $0.lowercased() + "-mimeapps.list" } + ["mimeapps.list"]
        let groups = ["Default Applications", "Added Associations", "Removed Associations"]
        let applications = directories.data.map { $0 + "/applications" }
        for directory in directories.configuration + applications {
            for name in names {
                guard let file = text(directory + "/" + name).map({ KeyFile($0, groups: Set(groups)) }) else { continue }
                lists.append(Associations(defaults: file.groups[groups[0]] ?? [:], added: file.groups[groups[1]] ?? [:],
                                          removed: file.groups[groups[2]] ?? [:]))
            }
        }
        caches = applications.compactMap { text($0 + "/mimeinfo.cache") }
            .map { KeyFile($0, groups: ["MIME Cache"]).groups["MIME Cache"] ?? [:] }
    }

    /// The applications for the first of `types` (a type and its ancestry)
    /// that has any, the default one first.
    public func applications(for types: [String]) -> [DesktopEntry] {
        var seen = Set<String>(), result: [DesktopEntry] = []
        for type in types {
            for id in candidates(for: type) where seen.insert(id).inserted {
                if let entry = entry(id) { result.append(entry) }
            }
        }
        return result
    }

    public func defaultApplication(for types: [String]) -> DesktopEntry? {
        for type in types {
            for id in candidates(for: type) { if let entry = entry(id) { return entry } }
        }
        return nil
    }

    private func candidates(for type: String) -> [String] {
        var result = lists.flatMap { KeyFile.list($0.defaults[type] ?? "") }
        // Removed in a list: not taken from it nor from the ones after it.
        var removed = Set<String>()
        for list in lists {
            result += KeyFile.list(list.added[type] ?? "").filter { !removed.contains($0) }
            removed.formUnion(KeyFile.list(list.removed[type] ?? ""))
        }
        return result + caches.flatMap { KeyFile.list($0[type] ?? "") }.filter { !removed.contains($0) }
    }

    /// The installed, runnable application `id`.
    private func entry(_ id: String) -> DesktopEntry? {
        guard !id.contains("/") else { return nil }
        for directory in directories.data.map({ $0 + "/applications/" }) {
            guard let file = Self.file(id, in: directory),
                  let data = FileManager.default.contents(atPath: file) else { continue }
            guard let entry = DesktopEntry(String(decoding: data, as: UTF8.self), id: id, path: file),
                  entry.isApplication, !entry.isHidden, let program = entry.arguments().first,
                  BaseDirectories.program(program, path: path) != nil else { return nil }
            return entry
        }
        return nil
    }

    /// "kde-kate.desktop" may be kde/kate.desktop.
    private static func file(_ id: String, in directory: String) -> String? {
        if access(directory + id, R_OK) == 0 { return directory + id }
        guard let mark = id.firstIndex(of: "-") else { return nil }
        let folder = directory + id[..<mark] + "/"
        return access(folder, X_OK) == 0 ? file(String(id[id.index(after: mark)...]), in: folder) : nil
    }
}
