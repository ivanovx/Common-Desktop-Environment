import CDEFreedesktop
import CDEText

public enum DesktopApplicationParser {
    public static func parse(_ text: String, id: String, filePath: String) -> DesktopApplication? {
        DesktopEntry(text, id: id, path: filePath).flatMap { parse($0) }
    }

    static func parse(_ entry: DesktopEntry) -> DesktopApplication? {
        guard entry.isApplication, !entry.isHidden, !entry.flag("NoDisplay"),
              let name = entry.value("Name"), !name.isEmpty else { return nil }
        var command = entry.arguments()
        if entry.value("Exec") == nil, entry.flag("DBusActivatable") {
            command = ["gtk-launch", entry.id.hasSuffix(".desktop") ? String(entry.id.dropLast(8)) : entry.id]
        }
        guard !command.isEmpty else { return nil }
        return DesktopApplication(
            id: entry.id, name: name, command: command, icon: entry.value("Icon"),
            categories: entry.list("Categories"), workingDirectory: entry.value("Path"),
            runsInTerminal: entry.runsInTerminal
        )
    }

    /// An application asked to open `files`.
    public static func opening(_ files: [String], with entry: DesktopEntry) -> DesktopApplication {
        DesktopApplication(
            id: entry.id, name: entry.name, command: entry.arguments(files: files), icon: entry.value("Icon"),
            categories: [], workingDirectory: entry.value("Path"), runsInTerminal: entry.runsInTerminal
        )
    }
}
