/// The XKB keyboard options that switch between the layouts.
public enum LayoutSwitchKey: String, CaseIterable, Sendable {
    case altShift = "grp:alt_shift_toggle"
    case ctrlShift = "grp:ctrl_shift_toggle"
    case winSpace = "grp:win_space_toggle"
    case altSpace = "grp:alt_space_toggle"
    case capsLock = "grp:caps_toggle"
    case rightAlt = "grp:toggle"
    case ctrlAlt = "grp:ctrl_alt_toggle"

    public var label: String {
        switch self {
        case .altShift: "Alt+Shift"
        case .ctrlShift: "Ctrl+Shift"
        case .winSpace: "Win+Space"
        case .altSpace: "Alt+Space"
        case .capsLock: "Caps Lock"
        case .rightAlt: "Right Alt"
        case .ctrlAlt: "Ctrl+Alt"
        }
    }
}
