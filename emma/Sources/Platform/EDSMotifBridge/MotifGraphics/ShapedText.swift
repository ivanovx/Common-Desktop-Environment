import CCairo
#if canImport(Glibc)
import Glibc
#endif

/// A line laid out by Pango in the font of a Cairo context.
final class ShapedText: @unchecked Sendable {
    private let layout: TextShaping.Object
    private let baseline: Double
    let extents: cairo_text_extents_t

    init?(_ text: String, context: OpaquePointer) {
        TextShaping.lock.lock()
        defer { TextShaping.lock.unlock() }
        guard let pango = TextShaping.shared, let layout = pango.layoutNew(pango.context) else { return nil }
        self.layout = layout
        if let description = pango.descriptionNew() {
            var matrix = cairo_matrix_t()
            cairo_get_font_matrix(context, &matrix)
            if let face = cairo_get_font_face(context), cairo_font_face_get_type(face) == CAIRO_FONT_TYPE_TOY {
                pango.setFamily(description, cairo_toy_font_face_get_family(face))
                pango.setWeight(description, cairo_toy_font_face_get_weight(face) == CAIRO_FONT_WEIGHT_BOLD ? 700 : 400)
                pango.setStyle(description, cairo_toy_font_face_get_slant(face) == CAIRO_FONT_SLANT_ITALIC ? 2 : 0)
            }
            pango.setSize(description, matrix.xx * TextShaping.scale)
            pango.setDescription(layout, description)
            pango.descriptionFree(description)
        }
        pango.setSingleParagraph(layout, 1)
        text.withCString { pango.setText(layout, $0, -1) }
        pango.updateLayout(context, layout)
        var ink = TextShaping.Rectangle(), logical = TextShaping.Rectangle()
        withUnsafeMutablePointer(to: &ink) { ink in
            withUnsafeMutablePointer(to: &logical) { pango.getExtents(layout, ink, $0) }
        }
        func units(_ value: Int32) -> Double { Double(value) / TextShaping.scale }
        baseline = units(pango.getBaseline(layout))
        extents = cairo_text_extents_t(x_bearing: units(ink.x), y_bearing: units(ink.y) - baseline,
                                       width: units(ink.width), height: units(ink.height),
                                       x_advance: units(logical.width), y_advance: 0)
    }

    func draw(_ context: OpaquePointer, x: Double, y: Double) {
        TextShaping.lock.lock()
        defer { TextShaping.lock.unlock() }
        cairo_move_to(context, x, y - baseline)
        TextShaping.shared?.showLayout(context, layout)
        cairo_new_path(context)
    }

    deinit {
        TextShaping.lock.lock()
        TextShaping.shared?.unref(layout)
        TextShaping.lock.unlock()
    }
}
