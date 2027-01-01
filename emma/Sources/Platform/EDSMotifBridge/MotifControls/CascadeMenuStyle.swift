import MotifGraphics
import MotifTheme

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
    /// With a logo in place of the text.
    public var logoBannerWidth = 40
    /// The empty space around the logo.
    public var logoMargin = 8.0
    /// Row height and icon size of the first level, then of the cascades.
    public var topRowHeight = 26
    public var topIconSize = 22
    public var rowHeight = 24
    public var iconSize = 20
    public var separatorHeight = 9

    public init() {}

    public static let standard = CascadeMenuStyle()
}
