import DtPanelCore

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
        activeTop: RGBColor = RGBColor(hex: JDSTheme.taskActiveTop),
        activeBottom: RGBColor = RGBColor(hex: JDSTheme.taskActiveBottom),
        inactiveTop: RGBColor = RGBColor(hex: JDSTheme.taskTop),
        inactiveBottom: RGBColor = RGBColor(hex: JDSTheme.taskBottom),
        border: RGBColor = RGBColor(hex: JDSTheme.panelBorder),
        highlight: RGBColor = RGBColor(hex: JDSTheme.panelTextLight),
        shadow: RGBColor = RGBColor(hex: JDSTheme.panelBorder),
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
