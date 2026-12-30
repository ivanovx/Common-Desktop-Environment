import DtTermCore
import DtTermPango

/// Where the characters of one style are in the font, as Pango chose them.
/// With it a row of plain text is painted without a new layout; Pango still
/// lays out what needs more: combined characters, wide ones, and those that
/// come from another font.
final class GlyphTable {
    /// The font to paint with; valid as long as the table.
    let font: OpaquePointer
    /// From the top of a row to the line on which the text stands.
    let baseline: Double

    private let layout: OpaquePointer
    private let pangoFont: UnsafeMutablePointer<PangoFont>
    private let advance: Int32
    /// 0 stands for a character that has to be laid out.
    private var glyphs: [UInt32: UInt] = [:]

    /// For the font and style that `layout` has now; nil when each character
    /// has to be laid out, as in a font whose letters differ in width.
    init?(layout: OpaquePointer, cellWidth: Int) {
        pango_layout_set_text(layout, "M", 1)
        guard let run = Self.onlyGlyph(of: layout), let pangoFont = run.font,
              let font = pango_cairo_font_get_scaled_font(OpaquePointer(pangoFont)) else { return nil }
        self.layout = layout
        self.font = font
        self.pangoFont = pangoFont
        advance = Int32(cellWidth) * PANGO_SCALE
        baseline = Double(pango_layout_get_baseline(layout)) / Double(PANGO_SCALE)
        guard Self.fits(run.width, advance) else { return nil }
        g_object_ref(pangoFont)
    }

    /// A cell is a whole number of pixels, a letter in some fonts is a part of
    /// a pixel narrower; each one is painted at its own cell anyway.
    private static func fits(_ width: Int32, _ advance: Int32) -> Bool {
        width <= advance && width > advance - PANGO_SCALE
    }

    deinit { g_object_unref(pangoFont) }

    /// The glyph of `cell`, or nil when Pango has to lay it out. The layout
    /// must have the style of the table.
    func glyph(for cell: TerminalCell) -> UInt? {
        guard cell.width == 1, cell.standsAlone else { return nil }
        if let known = glyphs[cell.glyph] { return known == 0 ? nil : known }
        let glyph = find(cell.glyph)
        glyphs[cell.glyph] = glyph
        return glyph == 0 ? nil : glyph
    }

    private func find(_ scalar: UInt32) -> UInt {
        guard let scalar = UnicodeScalar(scalar) else { return 0 }
        let text = Array(String(scalar).utf8)
        text.withUnsafeBytes { pango_layout_set_text(layout, $0.bindMemory(to: CChar.self).baseAddress, Int32($0.count)) }
        guard let run = Self.onlyGlyph(of: layout), run.font == pangoFont, Self.fits(run.width, advance),
              run.isPlain else { return 0 }
        return UInt(run.glyph)
    }

    private struct Glyph {
        let glyph: UInt32
        let font: UnsafeMutablePointer<PangoFont>?
        let width: Int32
        /// Exactly at its place, and there is a picture for it in the font.
        let isPlain: Bool
    }

    /// The glyph of a layout that has just one.
    private static func onlyGlyph(of layout: OpaquePointer) -> Glyph? {
        guard let line = pango_layout_get_line_readonly(layout, 0), let runs = line.pointee.runs,
              runs.pointee.next == nil, let data = runs.pointee.data else { return nil }
        let run = data.assumingMemoryBound(to: PangoGlyphItem.self).pointee
        guard let item = run.item, let string = run.glyphs, string.pointee.num_glyphs == 1,
              let info = string.pointee.glyphs?.pointee else { return nil }
        return Glyph(glyph: info.glyph, font: item.pointee.analysis.font, width: info.geometry.width,
                     isPlain: info.geometry.x_offset == 0 && info.geometry.y_offset == 0
                         && info.glyph != UInt32(PANGO_GLYPH_EMPTY)
                         && info.glyph & UInt32(PANGO_GLYPH_UNKNOWN_FLAG) == 0)
    }
}
