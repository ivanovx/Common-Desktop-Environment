// The XDG base directories.

import EDSSystemPaths
import Foundation

public struct BaseDirectories: Equatable, Sendable {
    /// Most important first; the user's directory leads.
    public var configuration: [String]
    public var data: [String]

    public init(configuration: [String], data: [String]) {
        self.configuration = configuration
        self.data = data
    }

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        // The specification: a relative path is invalid and ignored.
        func absolute(_ name: String) -> [String] {
            (environment[name] ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        }
        func or(_ list: [String], _ standard: [String]) -> [String] { list.isEmpty ? standard : list }
        let home = environment["HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory()
        configuration = or(Array(absolute("XDG_CONFIG_HOME").prefix(1)), [home + "/.config"])
            + or(absolute("XDG_CONFIG_DIRS"), SystemPaths.current.configuration)
        data = or(Array(absolute("XDG_DATA_HOME").prefix(1)), [home + "/.local/share"])
        let installation = environment["EDS_INSTALLATION_TOP"].flatMap { $0.isEmpty ? nil : $0 } ?? "/usr/dt"
        for directory in [installation + "/share"] + or(absolute("XDG_DATA_DIRS"), ["/usr/local/share", "/usr/share"])
        where !data.contains(directory) { data.append(directory) }
    }

    /// The program `name` on `path`, or `name` itself when it is a path.
    public static func program(_ name: String, path: String?) -> String? {
        if name.contains("/") { return access(name, X_OK) == 0 ? name : nil }
        return (path ?? "/usr/local/bin:/usr/bin:/bin").split(separator: ":").lazy
            .map { $0 + "/" + name }.first { access($0, X_OK) == 0 }
    }
}
