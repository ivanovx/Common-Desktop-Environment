/// What the welcome window opens.
public enum WelcomeTopic: CaseIterable, Sendable {
    case files, terminal, editor, settings, appearance, applications

    /// A name of assets/icons.
    public var icon: String {
        switch self {
        case .files: "system-file-manager"
        case .terminal: "utilities-terminal"
        case .editor: "accessories-text-editor"
        case .settings: "preferences-system"
        case .appearance: "preferences-desktop-wallpaper"
        case .applications: "applications-other"
        }
    }

    /// A program of the desktop and its arguments.
    public func command(home: String) -> [String] {
        switch self {
        case .files: ["dtfile", "-dir", home]
        case .terminal: ["dtterm"]
        case .editor: ["dtpad"]
        case .settings: ["dtcontrol"]
        case .appearance: ["dtstyle"]
        case .applications: ["dtaction", "Dtappmgr"]
        }
    }
}
