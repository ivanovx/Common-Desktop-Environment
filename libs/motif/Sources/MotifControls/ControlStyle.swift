import MotifTheme

/// Colors and metrics of the GTK2/JDS-style Motif controls. One place to
/// restyle every dialog, menu and button of the desktop.
public struct ControlStyle: Sendable {
    public var windowBackground = RGBColor(red: 0.91, green: 0.92, blue: 0.93)
    public var windowLight = RGBColor(red: 0.99, green: 0.99, blue: 0.99)
    public var windowShadow = RGBColor(red: 0.40, green: 0.42, blue: 0.44)
    /// Same title bar as the window frames.
    public var titleStops = WindowPalette.active.titleStops
    public var titleText = RGBColor(red: 1, green: 1, blue: 1)

    public var text = RGBColor(red: 0.16, green: 0.17, blue: 0.18)
    public var disabledText = RGBColor(red: 0.58, green: 0.60, blue: 0.62)
    public var focus = RGBColor(red: 0.31, green: 0.43, blue: 0.56)
    public var listText = RGBColor(red: 0.14, green: 0.15, blue: 0.16)
    public var rowHighlight = RGBColor(red: 0.87, green: 0.89, blue: 0.91)
    public var divider = RGBColor(red: 0.69, green: 0.71, blue: 0.73)

    public var buttonTop = RGBColor(red: 0.98, green: 0.98, blue: 0.98)
    public var buttonBottom = RGBColor(red: 0.82, green: 0.84, blue: 0.86)
    public var buttonPressedTop = RGBColor(red: 0.80, green: 0.82, blue: 0.84)
    public var buttonPressedBottom = RGBColor(red: 0.92, green: 0.93, blue: 0.94)
    public var buttonBorder = RGBColor(red: 0.44, green: 0.46, blue: 0.48)

    public var checkFill = RGBColor(red: 0.99, green: 0.99, blue: 0.99)
    public var checkBorder = RGBColor(red: 0.42, green: 0.44, blue: 0.46)
    public var checkMark = RGBColor(red: 0.22, green: 0.32, blue: 0.42)

    public var fieldFill = RGBColor(red: 0.99, green: 0.99, blue: 0.99)
    public var fieldBorder = RGBColor(red: 0.40, green: 0.43, blue: 0.46)
    public var fieldText = RGBColor(red: 0.13, green: 0.14, blue: 0.15)
    public var caret = RGBColor(red: 0.20, green: 0.31, blue: 0.42)

    public var menuText = RGBColor(red: 0.12, green: 0.13, blue: 0.15)
    public var menuSelection = RGBColor(red: 0.31, green: 0.43, blue: 0.56)
    public var menuSelectedText = RGBColor(red: 1, green: 1, blue: 1)
    public var menuSeparator = RGBColor(red: 0.66, green: 0.68, blue: 0.70)

    public var fontFamily = "Sans"
    public var buttonHeight = 25

    public init() {}

    public static let standard = ControlStyle()
}
