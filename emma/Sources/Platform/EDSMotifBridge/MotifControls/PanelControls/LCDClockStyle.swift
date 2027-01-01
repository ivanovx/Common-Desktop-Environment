import MotifTheme

/// Colors of the two-line LCD clock: dark segments on the orange of the
/// Launch button.
public struct LCDClockStyle: Sendable {
    public var backgroundStops = LaunchButtonStyle.standard.faceStops
    public var border = LaunchButtonStyle.standard.border
    public var segment = RGBColor(hex: 0x2A1203)
    public var unlitAlpha = 0.10
    public var date = RGBColor(hex: 0xFFFFFF)
    public var dateShadow = RGBColor(hex: 0x6B2C05)
    public var fontFamily = "Sans"
    public var dateFontSize = 9.5

    public init() {}

    public static let standard = LCDClockStyle()
}
