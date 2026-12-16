import MotifTheme

public struct RGBColor: Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    public init(red: Double, green: Double, blue: Double) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
    }
}

public struct WindowPalette: Sendable {
    public let activeTop: RGBColor
    public let activeBottom: RGBColor
    public let inactiveTop: RGBColor
    public let inactiveBottom: RGBColor
    public let border: RGBColor
    public let highlight: RGBColor
    public let shadow: RGBColor
    public let titleText: RGBColor

    public init(
        activeTop: RGBColor = RGBColor(hex: MotifTheme.activeTitleTop),
        activeBottom: RGBColor = RGBColor(hex: MotifTheme.activeTitleBottom),
        inactiveTop: RGBColor = RGBColor(hex: MotifTheme.inactiveTitleTop),
        inactiveBottom: RGBColor = RGBColor(hex: MotifTheme.inactiveTitleBottom),
        border: RGBColor = RGBColor(hex: MotifTheme.controlBorder),
        highlight: RGBColor = RGBColor(hex: MotifTheme.controlHighlight),
        shadow: RGBColor = RGBColor(hex: MotifTheme.controlBorder),
        titleText: RGBColor = RGBColor(hex: MotifTheme.titleText)
    ) {
        self.activeTop = activeTop
        self.activeBottom = activeBottom
        self.inactiveTop = inactiveTop
        self.inactiveBottom = inactiveBottom
        self.border = border
        self.highlight = highlight
        self.shadow = shadow
        self.titleText = titleText
    }
}
