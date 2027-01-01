import CCairo
import EDSImages
import Foundation
import MotifTheme

/// A one-color drawing (a logo) kept as outlines and filled by Cairo in the
/// pixels of the screen: sharp at any size and display scale, also turned,
/// and without librsvg.
public struct VectorArtwork: Sendable {
    public let paths: [VectorPath]
    private let origin: VectorPath.Point
    /// The size of the drawing in its own units, without the empty margin.
    private let width: Double, height: Double

    /// Reads the `<path>` elements of an SVG document; nil when it has
    /// none or one of them is not understood.
    public init?(svg text: String) {
        var paths: [VectorPath] = []
        for element in text.components(separatedBy: "<path").dropFirst() {
            let attributes = element.prefix { $0 != ">" }
            guard let start = attributes.range(of: " d=\"")?.upperBound,
                  let end = attributes[start...].firstIndex(of: "\""),
                  let path = VectorPath(data: String(attributes[start..<end]),
                                        isEvenOdd: attributes.contains("fill-rule=\"evenodd\"")) else { return nil }
            paths.append(path)
        }
        let boxes = paths.compactMap(\.bounds)
        guard let left = boxes.map(\.least.x).min(), let top = boxes.map(\.least.y).min(),
              let right = boxes.map(\.greatest.x).max(), let bottom = boxes.map(\.greatest.y).max(),
              right > left, bottom > top else { return nil }
        self.paths = paths
        origin = VectorPath.Point(left, top)
        width = right - left
        height = bottom - top
    }

    /// Width divided by height.
    public var aspectRatio: Double { width / height }

    /// Fills the drawing with its top left corner at (`x`, `y`).
    public func draw(_ context: OpaquePointer, x: Double, y: Double, height drawnHeight: Double, color: RGBColor) {
        cairo_save(context)
        defer { cairo_restore(context) }
        cairo_translate(context, x, y)
        cairo_scale(context, drawnHeight / height, drawnHeight / height)
        cairo_translate(context, -origin.x, -origin.y)
        CairoDrawing.setSource(context, color)
        for path in paths {
            cairo_new_path(context)
            for element in path.elements {
                switch element {
                case .move(let point): cairo_move_to(context, point.x, point.y)
                case .line(let point): cairo_line_to(context, point.x, point.y)
                case .curve(let a, let b, let end): cairo_curve_to(context, a.x, a.y, b.x, b.y, end.x, end.y)
                case .close: cairo_close_path(context)
                }
            }
            cairo_set_fill_rule(context, path.isEvenOdd ? CAIRO_FILL_RULE_EVEN_ODD : CAIRO_FILL_RULE_WINDING)
            cairo_fill(context)
        }
    }
}
