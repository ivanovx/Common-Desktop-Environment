import CX11
import MotifTheme

/// Caches X color-name lookups.
///
/// XParseColor() on a color *name* ("gray", "SlateBlue") is a synchronous
/// round trip to the X server. Frames used to resolve eight names per
/// repaint; resolved values never change for a display, so each name is
/// looked up once. X thread only.
public final class ColorResolver {
    private let display: OpaquePointer
    private let colormap: Colormap
    private var cache: [String: RGBColor?] = [:]

    public init(display: OpaquePointer, colormap: Colormap) {
        self.display = display
        self.colormap = colormap
    }

    public func color(_ name: String?) -> RGBColor? {
        guard let name, !name.isEmpty else { return nil }
        if let cached = cache[name] { return cached }
        var color = XColor()
        let resolved: RGBColor?
        if name.withCString({ XParseColor(display, colormap, $0, &color) }) != 0 {
            resolved = RGBColor(
                red: Double(color.red) / Double(UInt16.max),
                green: Double(color.green) / Double(UInt16.max),
                blue: Double(color.blue) / Double(UInt16.max)
            )
        } else {
            resolved = nil
        }
        cache[name] = resolved
        return resolved
    }

    public func color(_ name: String?, fallback: RGBColor) -> RGBColor {
        color(name) ?? fallback
    }
}
