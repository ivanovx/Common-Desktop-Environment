// The parts of the Style Manager and its command line (Main.c).

/// In the order of the icons.
public enum StyleComponent: String, CaseIterable, Sendable {
    case color, font, backdrop, keyboard, mouse, beep, screen, window, startup

    public var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// Names of the icon, best first.
    public var icon: String {
        switch self {
        case .color: "DtColor|preferences-desktop-theme"
        case .font: "DtFont|preferences-desktop-font"
        case .backdrop: "DtBkdrp|preferences-desktop-wallpaper"
        case .keyboard: "DtKeybd|input-keyboard"
        case .mouse: "DtMouse|input-mouse"
        case .beep: "DtBeep|multimedia-volume-control"
        case .screen: "DtScrn|video-display"
        case .window: "DtDtwm|preferences-desktop-workspaces"
        case .startup: "DtStart|preferences-system"
        }
    }
}
