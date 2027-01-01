// The autostart specification: programs to start with the session, from
// $XDG_CONFIG_HOME/autostart and $XDG_CONFIG_DIRS/autostart.

import Foundation

public enum Autostart {
    /// The entries to start, by file name. A file of the user hides the one
    /// with the same name of the system, also when it only says Hidden=true.
    public static func entries(directories: [String], desktops: [String], path: String?) -> [DesktopEntry] {
        var seen = Set<String>(), result: [DesktopEntry] = []
        for directory in directories.map({ $0 + "/autostart" }) {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
            where name.hasSuffix(".desktop") && seen.insert(name).inserted {
                guard let data = FileManager.default.contents(atPath: directory + "/" + name), data.count < 1 << 20,
                      let entry = DesktopEntry(String(decoding: data, as: UTF8.self), id: name,
                                               path: directory + "/" + name),
                      starts(entry, desktops: desktops, path: path) else { continue }
                result.append(entry)
            }
        }
        return result.sorted { $0.id < $1.id }
    }

    static func starts(_ entry: DesktopEntry, desktops: [String], path: String?) -> Bool {
        guard entry.isApplication, !entry.isHidden, !entry.arguments().isEmpty else { return false }
        // GNOME's and others' settings programs switch an entry off with it.
        if let enabled = entry.value("X-GNOME-Autostart-enabled"), enabled.lowercased() == "false" { return false }
        let only = entry.list("OnlyShowIn"), not = entry.list("NotShowIn")
        if !only.isEmpty, !only.contains(where: desktops.contains) { return false }
        if not.contains(where: desktops.contains) { return false }
        if let program = entry.value("TryExec"), !program.isEmpty,
           BaseDirectories.program(program, path: path) == nil { return false }
        return true
    }
}
