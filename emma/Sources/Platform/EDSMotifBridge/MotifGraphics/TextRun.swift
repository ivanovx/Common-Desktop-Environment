import CCairo
import Foundation

/// A piece of text in one font, ready to be drawn again and again: what
/// Cairo's "toy" text calls work out anew each time.
struct TextRun: @unchecked Sendable {
    enum Content {
        /// One glyph for each Unicode scalar, from x = 0 on the baseline.
        case glyphs([cairo_glyph_t])
        /// Text the font cannot show by itself, laid out by Pango.
        case shaped(ShapedText)
    }

    let content: Content
    let extents: cairo_text_extents_t

    init(_ text: String, font: OpaquePointer, context: OpaquePointer) {
        let glyphs = Self.glyphs(text, font)
        // Glyph 0 is the box for a character that the font does not have.
        if !text.isEmpty, TextShaping.isNeeded(for: text) || glyphs.contains(where: { $0.index == 0 }),
           let shaped = ShapedText(text, context: context) {
            content = .shaped(shaped)
            extents = shaped.extents
            return
        }
        var extents = cairo_text_extents_t()
        text.withCString { cairo_scaled_font_text_extents(font, $0, &extents) }
        self.extents = extents
        content = .glyphs(glyphs)
    }

    private static func glyphs(_ text: String, _ font: OpaquePointer) -> [cairo_glyph_t] {
        var list: UnsafeMutablePointer<cairo_glyph_t>?
        var count: Int32 = 0
        var text = text
        let status = text.withUTF8 { bytes in
            bytes.withMemoryRebound(to: CChar.self) {
                cairo_scaled_font_text_to_glyphs(font, 0, 0, $0.baseAddress, Int32($0.count), &list, &count, nil, nil, nil)
            }
        }
        guard let list else { return [] }
        defer { cairo_glyph_free(list) }
        return status == CAIRO_STATUS_SUCCESS ? Array(UnsafeBufferPointer(start: list, count: Int(count))) : []
    }

    func draw(_ context: OpaquePointer, x: Double, y: Double) {
        switch content {
        case .shaped(let text): text.draw(context, x: x, y: y)
        case .glyphs(let glyphs):
            guard !glyphs.isEmpty else { return }
            withUnsafeTemporaryAllocation(of: cairo_glyph_t.self, capacity: glyphs.count) { moved in
                for (index, glyph) in glyphs.enumerated() {
                    moved.initializeElement(at: index, to: cairo_glyph_t(index: glyph.index, x: glyph.x + x, y: glyph.y + y))
                }
                cairo_show_glyphs(context, moved.baseAddress, Int32(glyphs.count))
            }
        }
    }
}
