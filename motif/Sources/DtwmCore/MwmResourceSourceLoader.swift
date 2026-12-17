import Foundation

/// Builds the ordered resource text consumed by the Swift resource converter.
/// Earlier sources have lower priority; later Xrm merges therefore override them.
public enum MwmResourceSourceLoader {
    public static func load(
        applicationIdentity: String,
        serverDatabase: String,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        hostName: String = ProcessInfo.processInfo.hostName
    ) -> String {
        let applicationClass = applicationIdentity == "mwm" ? "Mwm" : "Dtwm"
        let locale = environment["LC_ALL"] ?? environment["LC_MESSAGES"] ?? environment["LANG"] ?? "C"
        var sources: [String] = []

        func appendFile(_ path: String) {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return }
            sources.append(text)
        }

        let systemSearch = environment["XFILESEARCHPATH"]
            ?? "/etc/X11/%L/app-defaults/%N:/etc/X11/app-defaults/%N:/usr/share/X11/%L/app-defaults/%N:/usr/share/X11/app-defaults/%N:/usr/lib/X11/%L/app-defaults/%N:/usr/lib/X11/app-defaults/%N"
        for path in expandSearchPath(systemSearch, className: applicationClass, locale: locale) {
            appendFile(path)
        }

        let userSearch = environment["XUSERFILESEARCHPATH"]
            ?? homeDirectory.appendingPathComponent("%N").path
        for path in expandSearchPath(userSearch, className: applicationClass, locale: locale) {
            appendFile(path)
        }
        if let applicationResourceDirectory = environment["XAPPLRESDIR"] {
            appendFile(URL(fileURLWithPath: applicationResourceDirectory)
                .appendingPathComponent(applicationClass).path)
        }

        if serverDatabase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            appendFile(homeDirectory.appendingPathComponent(".Xdefaults").path)
        }
        if !serverDatabase.isEmpty { sources.append(serverDatabase) }
        if let xEnvironment = environment["XENVIRONMENT"] {
            appendFile(xEnvironment)
        } else {
            appendFile(homeDirectory.appendingPathComponent(".Xdefaults-\(hostName)").path)
        }
        return sources.joined(separator: "\n")
    }

    private static func expandSearchPath(_ value: String, className: String, locale: String) -> [String] {
        let components = locale.split(separator: ".", maxSplits: 1).map(String.init)
        let languageAndTerritory = (components.first ?? "C").split(separator: "_", maxSplits: 1).map(String.init)
        let language = languageAndTerritory.first ?? "C"
        let territory = languageAndTerritory.count > 1 ? languageAndTerritory[1] : ""
        let codeset = components.count > 1 ? components[1] : ""
        return value.split(separator: ":", omittingEmptySubsequences: true).map { component in
            var path = String(component)
            let substitutions: [(String, String)] = [
                ("%N", className), ("%T", "app-defaults"), ("%S", ""),
                ("%L", locale), ("%l", language), ("%t", territory), ("%c", codeset),
                ("%C", ""),
            ]
            for (marker, replacement) in substitutions {
                path = path.replacingOccurrences(of: marker, with: replacement)
            }
            return path
        }
    }
}
