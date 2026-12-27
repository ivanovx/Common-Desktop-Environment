import CCairo
import CX11
import MotifGraphics
import MotifTheme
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

/// Look of the cascading (start) menu: a light body, a blue gradient
/// selection and, on the first level only, a vertical banner.
public struct CascadeMenuStyle: Sendable {
    public var background = RGBColor(hex: 0xFFFFFF)
    public var border = RGBColor(hex: 0x0855DD)
    public var light = RGBColor(hex: 0xFFFFFF)
    public var text = RGBColor(hex: 0x1C1E21)
    public var selectedText = RGBColor(hex: 0xFFFFFF)
    public var selectionTop = RGBColor(hex: 0x3F8CF3)
    public var selectionBottom = RGBColor(hex: 0x1F5FD0)
    public var selectionBorder = RGBColor(hex: 0x0A3DA8)
    public var separatorDark = RGBColor(hex: 0xB9BABB)
    public var bannerLeft = RGBColor(hex: 0x0046C8)
    public var bannerRight = RGBColor(hex: 0x288EFF)
    public var bannerText = RGBColor(hex: 0xFFFFFF)
    public var fontFamily = "Sans"
    public var fontSize = 12.0
    public var bannerFontSize = 14.0
    public var bannerWidth = 26
    /// Row height and icon size of the first level, then of the cascades.
    public var topRowHeight = 26
    public var topIconSize = 22
    public var rowHeight = 24
    public var iconSize = 20
    public var separatorHeight = 9

    public init() {}

    public static let standard = CascadeMenuStyle()
}
