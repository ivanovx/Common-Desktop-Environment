import Foundation

/// Builds the ordered resource text consumed by the Swift resource converter.
/// Earlier sources have lower priority; later Xrm merges therefore override them.
public enum MwmResourceSourceLoader {
    public static func load(
        applicationIdentity: String,
        applicationName: String? = nil,
        serverDatabase: String,
        screenDatabase: String = "",
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        hostName: String = ProcessInfo.processInfo.hostName
    ) -> String {
        let applicationClass = applicationIdentity == "mwm" ? "Mwm" : "Dtwm"
        let resourceName = applicationName ?? applicationIdentity
        let locale = environment["LC_ALL"] ?? environment["LC_MESSAGES"] ?? environment["LANG"] ?? "C"
        var customizationDatabase = ResourceDatabase(screenDatabase)
        customizationDatabase.merge(serverDatabase)
        let customization = customizationDatabase.value(
            names: [resourceName, "customization"],
            classes: [applicationClass, "Customization"]
        ) ?? ""
        var sources: [String] = []

        func appendFile(_ path: String) {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return }
            sources.append(text)
        }

        func appendFirstFile(in searchPath: String) {
            for path in expandSearchPath(
                searchPath,
                className: applicationClass,
                locale: locale,
                customization: customization,
                defaultSearchPath: defaultSystemSearchPath
            ) {
                guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
                sources.append(text)
                return
            }
        }

        let systemSearch = environment["XFILESEARCHPATH"]
            ?? "/etc/X11/%L/app-defaults/%N:/etc/X11/app-defaults/%N:/usr/share/X11/%L/app-defaults/%N:/usr/share/X11/app-defaults/%N:/usr/lib/X11/%L/app-defaults/%N:/usr/lib/X11/app-defaults/%N"
        appendFirstFile(in: systemSearch)

        let userSearch = environment["XUSERFILESEARCHPATH"]
            ?? defaultUserSearchPath(
                homeDirectory: homeDirectory,
                applicationResourceDirectory: environment["XAPPLRESDIR"]
            )
        appendFirstFile(in: userSearch)

        if serverDatabase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            appendFile(homeDirectory.appendingPathComponent(".Xdefaults").path)
        }
        if !screenDatabase.isEmpty { sources.append(screenDatabase) }
        if !serverDatabase.isEmpty { sources.append(serverDatabase) }
        if let xEnvironment = environment["XENVIRONMENT"] {
            appendFile(xEnvironment)
        } else {
            appendFile(homeDirectory.appendingPathComponent(".Xdefaults-\(hostName)").path)
        }
        return sources.joined(separator: "\n")
    }

    private static func defaultUserSearchPath(
        homeDirectory: URL,
        applicationResourceDirectory: String?
    ) -> String {
        let root = applicationResourceDirectory ?? homeDirectory.path
        let entries = [
            "\(root)/%C/%N/%L", "\(root)/%C/%N/%l", "\(root)/%C/%N",
            "\(root)/%N/%L", "\(root)/%N/%l", "\(root)/%N",
        ]
        if applicationResourceDirectory != nil {
            return (entries + ["\(homeDirectory.path)/%N"]).joined(separator: ":")
        }
        return entries.joined(separator: ":")
    }

    private static let defaultSystemSearchPath = "/etc/X11/%L/app-defaults/%N:/etc/X11/app-defaults/%N:/usr/share/X11/%L/app-defaults/%N:/usr/share/X11/app-defaults/%N:/usr/lib/X11/%L/app-defaults/%N:/usr/lib/X11/app-defaults/%N"

    private static func expandSearchPath(
        _ value: String,
        className: String,
        locale: String,
        customization: String,
        defaultSearchPath: String
    ) -> [String] {
        let localeComponents = locale.split(separator: ".", maxSplits: 1).map(String.init)
        let languageAndTerritory = (localeComponents.first ?? "C").split(separator: "_", maxSplits: 1).map(String.init)
        let language = languageAndTerritory.first ?? "C"
        let territory = languageAndTerritory.count > 1 ? languageAndTerritory[1] : ""
        let codeset = localeComponents.count > 1 ? localeComponents[1] : ""
        var components: [String] = []
        for component in value.split(separator: ":", omittingEmptySubsequences: false) {
            let raw = component.isEmpty ? "%N%S" : String(component)
            components.append(contentsOf: raw.replacingOccurrences(of: "%D", with: defaultSearchPath)
                .split(separator: ":", omittingEmptySubsequences: false).map(String.init))
        }
        return components.map { component in
            var path = component
            path = path.replacingOccurrences(of: "%%", with: "\u{0}")
            let substitutions: [(String, String)] = [
                ("%N", className), ("%T", "app-defaults"), ("%S", ""),
                ("%L", locale), ("%l", language), ("%t", territory), ("%c", codeset),
                ("%C", customization), ("%D", defaultSearchPath),
            ]
            for (marker, replacement) in substitutions {
                path = path.replacingOccurrences(of: marker, with: replacement)
            }
            return path.replacingOccurrences(of: "\u{0}", with: "%")
        }
    }
}
