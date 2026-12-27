/// A color with straight (not premultiplied) alpha.
@frozen public struct RGBA: Hashable, Sendable {
    public var r: UInt8, g: UInt8, b: UInt8, a: UInt8

    @inlinable public init(r: UInt8, g: UInt8, b: UInt8, a: UInt8 = 255) { self.r = r; self.g = g; self.b = b; self.a = a }

    public static let transparent = RGBA(r: 0, g: 0, b: 0, a: 0)
    public static let black = RGBA(r: 0, g: 0, b: 0)
    public static let white = RGBA(r: 255, g: 255, b: 255)

    /// From a pixel of Cairo (ARGB32), whose channels are multiplied by the alpha.
    public init(premultiplied value: UInt32) {
        let alpha = value >> 24
        guard alpha > 0 else { self = .transparent; return }
        func channel(_ shift: UInt32) -> UInt8 {
            UInt8(min(255, (((value >> shift) & 0xFF) * 255 + alpha / 2) / alpha))
        }
        self.init(r: channel(16), g: channel(8), b: channel(0), a: UInt8(alpha))
    }

    /// As a pixel of Cairo (ARGB32).
    @inlinable public var premultiplied: UInt32 {
        let alpha = UInt32(a)
        func channel(_ value: UInt8) -> UInt32 { (UInt32(value) * alpha + 127) / 255 }
        return alpha << 24 | channel(r) << 16 | channel(g) << 8 | channel(b)
    }
}
