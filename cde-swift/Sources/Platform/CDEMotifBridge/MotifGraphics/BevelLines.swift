import CDEGeometry
import MotifTheme

/// The edges of a raised or sunken rectangle, one pixel wide each.
public enum BevelLines {
    /// Calls `line` for each edge, from the outside in; both ends belong to it.
    public static func draw(_ rect: PixelRect, base: PixelColor, raised: Bool, thickness: Int,
                            line: (_ x1: Int, _ y1: Int, _ x2: Int, _ y2: Int, _ color: PixelColor) -> Void) {
        let topLeft = raised ? base.lighter : base.darker
        let bottomRight = raised ? base.darker : base.lighter
        for inset in 0..<thickness {
            let left = rect.x + inset, top = rect.y + inset
            let right = rect.maxX - 1 - inset, bottom = rect.maxY - 1 - inset
            line(left, top, right, top, topLeft)
            line(left, top, left, bottom, topLeft)
            line(left, bottom, right, bottom, bottomRight)
            line(right, top, right, bottom, bottomRight)
        }
    }
}
