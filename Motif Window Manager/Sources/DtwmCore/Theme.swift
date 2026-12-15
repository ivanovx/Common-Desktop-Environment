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
        activeTop: RGBColor = RGBColor(hex: 0x625BC3),
        activeBottom: RGBColor = RGBColor(hex: 0x171744),
        inactiveTop: RGBColor = RGBColor(hex: 0x85829F),
        inactiveBottom: RGBColor = RGBColor(hex: 0x39374F),
        border: RGBColor = RGBColor(hex: 0x17162B),
        highlight: RGBColor = RGBColor(hex: 0xD6D4EA),
        shadow: RGBColor = RGBColor(hex: 0x080817),
        titleText: RGBColor = RGBColor(hex: 0xFFFFFF)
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
