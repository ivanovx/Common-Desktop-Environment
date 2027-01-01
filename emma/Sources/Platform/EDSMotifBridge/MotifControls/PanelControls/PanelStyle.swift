import MotifGraphics
import MotifTheme

/// Colors of the panel bar and its buttons: the blue of the window frames.
public struct PanelStyle: Sendable {
    /// Same gradient as the active title bar.
    public var barStops = WindowPalette.active.titleStops
    public var buttonStops = [
        GradientStop(0, 0x6BA7FF), GradientStop(0.12, 0x4A8FFB), GradientStop(0.55, 0x3A7CF0),
        GradientStop(1, 0x2C68DC),
    ]
    /// Active window, current workspace, pressed button: sunken and darker.
    public var activeStops = [
        GradientStop(0, 0x123A94), GradientStop(0.18, 0x1A479F), GradientStop(1, 0x2257BE),
    ]
    public var buttonBorder = RGBColor(hex: 0x0A3DA8)
    public var text = RGBColor(hex: 0xFFFFFF)
    public var textShadow = RGBColor(hex: 0x0F2F7A)
    public var fontFamily = "Sans"
    public var fontSize = 11.0

    public init() {}

    public static let standard = PanelStyle()
}
