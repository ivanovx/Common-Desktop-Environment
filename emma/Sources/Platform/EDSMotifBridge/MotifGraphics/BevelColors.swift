import MotifTheme
#if canImport(Glibc)
import Glibc
#endif

/// The four colors Motif derives from one background: the light top/left
/// edge, the dark bottom/right edge, and the select (armed/pressed) fill.
/// A value type: computed once per background and copied freely.
public struct BevelColors: Hashable, Sendable {
    public var background: RGBColor
    public var topShadow: RGBColor
    public var bottomShadow: RGBColor
    public var select: RGBColor
    /// Fill of a pressed (armed) push button; Motif uses the select color.
    public var arm: RGBColor { select }

    public init(background: RGBColor, topShadow: RGBColor, bottomShadow: RGBColor, select: RGBColor) {
        self.background = background
        self.topShadow = topShadow
        self.bottomShadow = bottomShadow
        self.select = select
    }

    /// Shadows and select color from `background`, as Motif's
    /// XmeGetDefaultThreeDColors computes them: the factors depend on how
    /// bright the background is, so dark and light themes keep visible edges.
    public init(background: RGBColor) {
        let brightness = 0.25 * background.red + 0.625 * background.green + 0.125 * background.blue
        let darker = { (factor: Double) in Self.scale(background) { $0 - $0 * factor } }
        let lighter = { (factor: Double) in Self.scale(background) { $0 + (1 - $0) * factor } }
        if brightness < 0.15 {
            self.init(background: background, topShadow: lighter(0.50), bottomShadow: lighter(0.30),
                      select: lighter(0.15))
        } else if brightness > 0.77 {
            self.init(background: background, topShadow: darker(0.20), bottomShadow: darker(0.45),
                      select: darker(0.15))
        } else {
            // Medium: the brighter the background, the less the top shadow
            // can lighten it and the more the bottom shadow darkens it.
            let top = 0.60 - brightness * 0.20
            let bottom = 0.45 - brightness * 0.05
            self.init(background: background, topShadow: lighter(top), bottomShadow: darker(bottom),
                      select: darker(0.15))
        }
    }

    private static func scale(_ color: RGBColor, _ channel: (Double) -> Double) -> RGBColor {
        RGBColor(red: channel(color.red), green: channel(color.green), blue: channel(color.blue))
    }
}
