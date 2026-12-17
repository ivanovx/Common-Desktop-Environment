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

/// One color of a multi-stop gradient; `offset` runs from 0 to 1.
public struct GradientStop: Equatable, Sendable {
    public let offset: Double
    public let color: RGBColor

    public init(_ offset: Double, _ color: RGBColor) {
        self.offset = offset
        self.color = color
    }

    public init(_ offset: Double, _ hex: UInt32) {
        self.init(offset, RGBColor(hex: hex))
    }
}

/// Colors of one window frame in one state (active or inactive). The edge
/// colors are one pixel lines from the outside in: light on the left side,
/// dark on the right and bottom, `border` between them.
public struct WindowPalette: Equatable, Sendable {
    public var titleStops: [GradientStop]
    public var border: RGBColor
    public var lightOuter: RGBColor
    public var lightInner: RGBColor
    public var darkOuter: RGBColor
    public var darkInner: RGBColor
    public var titleText: RGBColor
    /// Drop shadow of the title; nil draws plain text.
    public var titleShadow: RGBColor?
    /// Opacity of the title bar buttons (dimmed on inactive windows).
    public var controlOpacity: Double

    /// Glossy blue frame of the window that has the focus.
    public static let active = WindowPalette(
        titleStops: [
            GradientStop(0, 0x0058EE), GradientStop(0.04, 0x3593FF), GradientStop(0.06, 0x288EFF),
            GradientStop(0.08, 0x127DFF), GradientStop(0.10, 0x036FFC), GradientStop(0.14, 0x0262EE),
            GradientStop(0.20, 0x0057E5), GradientStop(0.24, 0x0054E3), GradientStop(0.56, 0x0055EB),
            GradientStop(0.66, 0x005BF5), GradientStop(0.76, 0x026AFE), GradientStop(0.86, 0x0062EF),
            GradientStop(0.93, 0x0052D6), GradientStop(1, 0x0046C8),
        ],
        border: RGBColor(hex: 0x0855DD),
        lightOuter: RGBColor(hex: 0x0831D9), lightInner: RGBColor(hex: 0x166AEE),
        darkOuter: RGBColor(hex: 0x00138C), darkInner: RGBColor(hex: 0x001EA0),
        titleText: RGBColor(hex: 0xFFFFFF), titleShadow: RGBColor(hex: 0x0F1089), controlOpacity: 1
    )

    /// The same frame, washed out, for every other window.
    public static let inactive = WindowPalette(
        titleStops: [
            GradientStop(0, 0x7697E7), GradientStop(0.03, 0x7E9EE3), GradientStop(0.06, 0x94AFE8),
            GradientStop(0.08, 0x97B4E9), GradientStop(0.14, 0x82A5E4), GradientStop(0.25, 0x7C9FE2),
            GradientStop(0.56, 0x7996DE), GradientStop(0.81, 0x7B99E1), GradientStop(0.89, 0x82A9E9),
            GradientStop(0.94, 0x80A5E7), GradientStop(1, 0x7A93DF),
        ],
        border: RGBColor(hex: 0x7B96E1),
        lightOuter: RGBColor(hex: 0x7286D6), lightInner: RGBColor(hex: 0x8FA9EA),
        darkOuter: RGBColor(hex: 0x5C70B8), darkInner: RGBColor(hex: 0x6A80CA),
        titleText: RGBColor(hex: 0xD8E4F8), titleShadow: nil, controlOpacity: 0.62
    )
}
