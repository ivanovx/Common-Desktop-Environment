import MotifGraphics
import MotifTheme

/// Colors of the panel's Launch button (JDS orange by default).
public struct LaunchButtonStyle: Sendable {
    public var top = RGBColor(hex: 0xF8A653)
    public var middle = RGBColor(hex: 0xE4721E)
    public var bottom = RGBColor(hex: 0xB4500D)
    public var pressedTop = RGBColor(hex: 0xC9600F)
    public var pressedBottom = RGBColor(hex: 0x9A430A)
    public var border = RGBColor(hex: 0x7A3407)
    public var text = RGBColor(hex: 0xFFFFFF)
    public var textShadow = RGBColor(hex: 0x6B2C05)
    /// Horizontal reach of the S-shaped right edge.
    public var curve = 20.0
    public var fontFamily = "Sans"
    public var fontSize = 13.0
    /// Height of the logo, and its distance from the text.
    public var logoHeight = 21.0
    public var logoGap = 7.0

    public init() {}

    public static let standard = LaunchButtonStyle()

    /// Vertical gradient of the released button.
    public var faceStops: [GradientStop] {
        [GradientStop(0, top), GradientStop(0.48, middle), GradientStop(1, bottom)]
    }
}
