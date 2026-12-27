import Foundation

public enum DesktopFolder {
    /// XDG_DESKTOP_DIR from `user-dirs.dirs`, otherwise `~/Desktop`.
    public static func path(home: String, configHome: String? = nil) -> String {
        let file = (configHome ?? home + "/.config") + "/user-dirs.dirs"
        let fallback = home + "/Desktop"
        guard let data = FileManager.default.contents(atPath: file) else { return fallback }
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("XDG_DESKTOP_DIR=") else { continue }
            let value = line.dropFirst("XDG_DESKTOP_DIR=".count).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                .replacingOccurrences(of: "$HOME", with: home)
            let path = (value as NSString).standardizingPath
            // "$HOME/" switches the folder off; the whole home directory
            // is not something to spread over the desktop.
            return value.hasPrefix("/") && path != (home as NSString).standardizingPath ? path : fallback
        }
        return fallback
    }

    /// Backgrounds: the user's own pictures, then the installed wallpapers.
    public static func wallpaperDirectories(home: String, installationTop: String?) -> [String] {
        let top = installationTop.flatMap { $0.isEmpty ? nil : $0 } ?? "/usr/dt"
        return [home + "/.dt/wallpapers", top + "/wallpapers"]
    }
}
