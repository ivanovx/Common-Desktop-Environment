// The default Motif colour calculation (`XmGetColorCalculation`, Motif
// Visual.c): from a background it derives the foreground, select (arm),
// top shadow and bottom shadow colours. The colour server needs it to give
// every palette entry its five colours, exactly as libXm would compute them,
// so C Motif programs and the colour server agree. Ported without linking
// libXm; the default thresholds are used (Motif reads them from screen
// resources, which CDE does not set).

public enum MotifColorCalculation {
    public struct RGB: Equatable, Sendable {
        public var red: UInt16, green: UInt16, blue: UInt16
        public init(red: UInt16, green: UInt16, blue: UInt16) { (self.red, self.green, self.blue) = (red, green, blue) }

        public static let black = RGB(red: 0, green: 0, blue: 0)
        public static let white = RGB(red: 65535, green: 65535, blue: 65535)
    }

    private static let maxShort = 65535
    private static let percentile = maxShort / 100
    private static let darkThreshold = 20 * percentile
    private static let lightThreshold = 93 * percentile
    private static let foregroundThreshold = 70 * percentile

    // Shading factors in percent.
    private static let liteSelect = 15, liteBottom = 40, liteTop = 20
    private static let loSelect = 15, loBottom = 60, loTop = 50
    private static let hiSelect = 15, hiBottom = 40, hiTop = 60
    private static let darkSelect = 15, darkBottom = 30, darkTop = 50

    /// `Brightness`: 75% intensity, 25% luminosity.
    public static func brightness(_ c: RGB) -> Int {
        let r = Int(c.red), g = Int(c.green), b = Int(c.blue)
        let intensity = (r + g + b) / 3
        let luminosity = Int(0.30 * Float(r) + 0.59 * Float(g) + 0.11 * Float(b))
        let light = (min(r, g, b) + max(r, g, b)) / 2
        return (intensity * 75 + light * 0 + luminosity * 25) / 100
    }

    public struct Derived: Equatable, Sendable {
        public var foreground: RGB
        public var select: RGB
        public var topShadow: RGB
        public var bottomShadow: RGB
    }

    public static func derive(from bg: RGB) -> Derived {
        let level = brightness(bg)
        func map(_ f: (Int) -> Int) -> RGB {
            RGB(red: UInt16(clamping: f(Int(bg.red))), green: UInt16(clamping: f(Int(bg.green))),
                blue: UInt16(clamping: f(Int(bg.blue))))
        }
        func lighter(_ factor: Int) -> RGB { map { $0 + factor * (maxShort - $0) / 100 } }
        func darker(_ factor: Int) -> RGB { map { $0 - ($0 * factor) / 100 } }

        if level < darkThreshold {
            return Derived(foreground: .white, select: lighter(darkSelect),
                           topShadow: lighter(darkTop), bottomShadow: lighter(darkBottom))
        }
        if level > lightThreshold {
            return Derived(foreground: .black, select: darker(liteSelect),
                           topShadow: darker(liteTop), bottomShadow: darker(liteBottom))
        }
        let select = loSelect + level * (hiSelect - loSelect) / maxShort
        let bottom = loBottom + level * (hiBottom - loBottom) / maxShort
        let top = loTop + level * (hiTop - loTop) / maxShort
        return Derived(foreground: level > foregroundThreshold ? .black : .white,
                       select: darker(select), topShadow: lighter(top), bottomShadow: darker(bottom))
    }
}
