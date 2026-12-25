import Foundation

/// One look for every window: dtwm draws the frames, so toolkits that would
/// draw their own title bar (client-side decorations) are asked not to.
/// Set in dtsession before any client starts, so the window manager, the
/// panel and everything they launch inherit it. A value the user already
/// set wins.
enum ToolkitEnvironment {
    /// The variables to set, given the current environment.
    static func defaults(existing: [String: String], qtGtkThemeAvailable: Bool) -> [String: String] {
        var wanted = [
            // GTK 3: no headerbar frame or shadow; dtwm frames the window.
            "GTK_CSD": "0",
            // Firefox: the system (window manager) title bar.
            "MOZ_GTK_TITLEBAR_DECORATION": "system",
        ]
        // Qt follows the GTK theme, so one theme colours both toolkits.
        // Only when the plugin is there: Qt warns about a missing one.
        if qtGtkThemeAvailable { wanted["QT_QPA_PLATFORMTHEME"] = "gtk3" }
        return wanted.filter { name, _ in (existing[name] ?? "").isEmpty }
    }

    /// Qt's GTK 3 platform theme plugin (qt5-/qt6-gtk-platformtheme).
    static func qtGtkThemeAvailable(fileManager: FileManager = .default) -> Bool {
        var directories = ["/usr/lib/qt5/plugins", "/usr/lib/qt6/plugins",
                           "/usr/lib64/qt5/plugins", "/usr/lib64/qt6/plugins"]
        if let entries = try? fileManager.contentsOfDirectory(atPath: "/usr/lib") {
            for entry in entries where entry.hasSuffix("-linux-gnu") {
                directories += ["/usr/lib/\(entry)/qt5/plugins", "/usr/lib/\(entry)/qt6/plugins"]
            }
        }
        if let path = ProcessInfo.processInfo.environment["QT_PLUGIN_PATH"] {
            directories += path.split(separator: ":").map(String.init)
        }
        return directories.contains { fileManager.fileExists(atPath: $0 + "/platformthemes/libqgtk3.so") }
    }

    /// Sets the defaults in this process's environment.
    static func apply() {
        let values = defaults(existing: ProcessInfo.processInfo.environment,
                              qtGtkThemeAvailable: qtGtkThemeAvailable())
        for (name, value) in values.sorted(by: { $0.key < $1.key }) {
            _ = setenv(name, value, 1)
            print("dtsession-swift: \(name)=\(value)")
        }
    }
}
