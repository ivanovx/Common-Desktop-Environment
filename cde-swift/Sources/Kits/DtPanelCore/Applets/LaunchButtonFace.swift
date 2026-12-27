/// What the user wants on the Launch button of the panel.
public enum LaunchButtonFace: String, CaseIterable, Sendable {
    case text, icon, both

    /// Its key in the panel settings.
    public static let settingsKey = "launch.face"

    public init(_ settings: AppletSettings) {
        self = settings.string(Self.settingsKey).flatMap(Self.init(rawValue:)) ?? .both
    }

    public var title: String {
        switch self {
        case .text: "Text"
        case .icon: "Icon"
        case .both: "Icon and text"
        }
    }
}
