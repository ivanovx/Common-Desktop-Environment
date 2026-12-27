/// One color of a multi-stop gradient; `offset` runs from 0 to 1.
public struct GradientStop: Hashable, Sendable {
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
