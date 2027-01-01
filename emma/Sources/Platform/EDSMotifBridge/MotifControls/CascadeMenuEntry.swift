import CCairo
import CX11
import MotifX11

/// One row of a cascading menu: a value, so a whole menu is a tree of
/// arrays without reference counting per row.
public struct CascadeMenuEntry: Sendable {
    public indirect enum Kind: Sendable {
        case item
        case submenu([CascadeMenuEntry])
        case separator
    }

    public let label: String
    /// Key passed to `CascadeMenu.iconProvider`; nil leaves the icon column empty.
    public let iconKey: String?
    public let kind: Kind
    /// Opaque value for the owner (index into its action table).
    public let tag: Int
    /// Greyed out and not selectable when false.
    public let isEnabled: Bool
    /// Draws a check mark in the icon column (current view, sort order, ...).
    public let isChecked: Bool
    /// Keyboard shortcut shown at the right edge ("Ctrl+C"); display only.
    public let shortcut: String?

    public init(label: String, iconKey: String? = nil, kind: Kind = .item, tag: Int = 0,
                isEnabled: Bool = true, isChecked: Bool = false, shortcut: String? = nil) {
        self.label = label
        self.iconKey = iconKey
        self.kind = kind
        self.tag = tag
        self.isEnabled = isEnabled
        self.isChecked = isChecked
        self.shortcut = shortcut
    }

    public static func separator() -> CascadeMenuEntry {
        CascadeMenuEntry(label: "", kind: .separator)
    }

    var children: [CascadeMenuEntry]? {
        if case .submenu(let children) = kind { return children }
        return nil
    }

    var isSelectable: Bool {
        guard isEnabled else { return false }
        if case .separator = kind { return false }
        if case .submenu(let children) = kind { return !children.isEmpty }
        return true
    }
}
