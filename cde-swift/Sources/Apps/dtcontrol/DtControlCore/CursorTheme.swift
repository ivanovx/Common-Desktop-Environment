import Foundation

/// An installed cursor theme.
public struct CursorTheme: Equatable, Sendable {
    /// The name of its folder: what `Xcursor.theme` says.
    public var id: String
    public var title: String
    /// The folder with the cursor files.
    public var directory: String

    /// XCURSOR_PATH, else where libXcursor and the desktop have themes.
    public static func searchPath(environment: [String: String] = ProcessInfo.processInfo.environment) -> [String] {
        let home = environment["HOME"] ?? NSHomeDirectory()
        let standard = "~/.local/share/icons:~/.icons:\(environment["CDE_INSTALLATION_TOP"] ?? "/usr/dt")/share/icons"
            + ":/usr/local/share/icons:/usr/share/icons:/usr/share/pixmaps"
        let path = environment["XCURSOR_PATH"].flatMap { $0.isEmpty ? nil : $0 } ?? standard
        return path.split(separator: ":").map { $0.hasPrefix("~") ? home + $0.dropFirst() : String($0) }
    }

    /// The first theme of a name wins, as in libXcursor.
    public static func installed(in path: [String]) -> [CursorTheme] {
        let files = FileManager.default
        var found: [String: CursorTheme] = [:]
        for folder in path {
            for id in (try? files.contentsOfDirectory(atPath: folder)) ?? [] where found[id] == nil {
                let cursors = "\(folder)/\(id)/cursors"
                guard files.fileExists(atPath: cursors + "/left_ptr") || files.fileExists(atPath: cursors + "/default") else { continue }
                let index = (try? String(contentsOfFile: "\(folder)/\(id)/index.theme", encoding: .utf8)).map(SystemInfo.keyValues)
                let title = index?["Name"].flatMap { $0.isEmpty ? nil : $0 } ?? id
                found[id] = CursorTheme(id: id, title: title, directory: cursors)
            }
        }
        return found.values.sorted { ($0.title.lowercased(), $0.id) < ($1.title.lowercased(), $1.id) }
    }

    /// The file of the first of `names` that the theme has.
    public func file(_ names: [String]) -> String? {
        names.lazy.map { directory + "/" + $0 }.first { FileManager.default.fileExists(atPath: $0) }
    }
}
