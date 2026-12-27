/// A color as 0xRRGGBB, for programs that draw with whole pixels.
public struct PixelColor: Hashable, Sendable {
    public let value: UInt32

    public init(_ value: UInt32) { self.value = value }

    public var red: Int { Int((value >> 16) & 0xFF) }
    public var green: Int { Int((value >> 8) & 0xFF) }
    public var blue: Int { Int(value & 0xFF) }

    public func scaled(_ factor: Double) -> PixelColor {
        func channel(_ value: Int) -> UInt32 { UInt32(max(0, min(255, Int(Double(value) * factor)))) }
        return PixelColor(channel(red) << 16 | channel(green) << 8 | channel(blue))
    }

    /// The light and the dark edge of a bevel on this color.
    public var lighter: PixelColor { scaled(1.35) }
    public var darker: PixelColor { scaled(0.55) }

    public static let black = PixelColor(0x000000)
    public static let white = PixelColor(0xFFFFFF)
}
