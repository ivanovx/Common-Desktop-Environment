/// _NET_WM_WINDOW_TYPE values and how the window manager treats them.
/// The first type a client lists that the manager knows wins (EWMH 1.5).
public enum EwmhWindowType: String, CaseIterable, Sendable {
    case normal = "_NET_WM_WINDOW_TYPE_NORMAL"
    case dialog = "_NET_WM_WINDOW_TYPE_DIALOG"
    case utility = "_NET_WM_WINDOW_TYPE_UTILITY"
    case toolbar = "_NET_WM_WINDOW_TYPE_TOOLBAR"
    case menu = "_NET_WM_WINDOW_TYPE_MENU"
    case splash = "_NET_WM_WINDOW_TYPE_SPLASH"
    case notification = "_NET_WM_WINDOW_TYPE_NOTIFICATION"
    case dropdownMenu = "_NET_WM_WINDOW_TYPE_DROPDOWN_MENU"
    case popupMenu = "_NET_WM_WINDOW_TYPE_POPUP_MENU"
    case tooltip = "_NET_WM_WINDOW_TYPE_TOOLTIP"
    case combo = "_NET_WM_WINDOW_TYPE_COMBO"
    case dnd = "_NET_WM_WINDOW_TYPE_DND"
    case dock = "_NET_WM_WINDOW_TYPE_DOCK"
    case desktop = "_NET_WM_WINDOW_TYPE_DESKTOP"

    /// The type for a client's _NET_WM_WINDOW_TYPE list (names in order).
    /// Without the property, transients are dialogs (EWMH recommendation).
    public static func resolve(_ names: [String], isTransient: Bool) -> EwmhWindowType {
        for name in names {
            if let type = EwmhWindowType(rawValue: name) { return type }
        }
        return isTransient ? .dialog : .normal
    }

    /// Gets a title bar and border.
    public var isDecorated: Bool {
        switch self {
        case .normal, .dialog, .utility, .toolbar: return true
        default: return false
        }
    }

    /// Behaves like a Motif transient: no iconify or maximize.
    public var isDialogLike: Bool {
        switch self {
        case .dialog, .utility, .toolbar, .menu: return true
        default: return false
        }
    }

    /// The user may move/resize it with the frame.
    public var isUserMovable: Bool {
        switch self {
        case .splash, .notification, .tooltip, .dnd, .dropdownMenu, .popupMenu, .combo: return false
        default: return true
        }
    }

    /// Listed in the task list / window cycling.
    public var showsInTaskbar: Bool {
        switch self {
        case .normal, .dialog: return true
        default: return false
        }
    }

    /// Gets keyboard focus when it is mapped.
    public var takesFocusOnMap: Bool {
        switch self {
        case .normal, .dialog, .utility, .toolbar: return true
        default: return false
        }
    }

    /// Kept above ordinary windows.
    public var staysOnTop: Bool {
        switch self {
        case .notification, .tooltip, .splash, .dropdownMenu, .popupMenu, .combo, .dnd: return true
        default: return false
        }
    }
}
