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

/// The runs drawn lately, for all threads. Two generations: when the young
/// one is full the old one goes, so what is on the screen stays and nothing
/// has to be sorted.
enum TextRuns {
    private struct Key: Hashable {
        /// The scaled font: face, size and scale. Referenced by the cache.
        let font: OpaquePointer
        let text: String
    }

    private static let limit = 300
    /// Longer than any label: a paragraph being measured.
    private static let longest = 200
    private static let lock = NSLock()
    /// Guarded by `lock`.
    nonisolated(unsafe) private static var young: [Key: TextRun] = [:]
    nonisolated(unsafe) private static var old: [Key: TextRun] = [:]

    static func run(_ text: String, _ context: OpaquePointer) -> TextRun? {
        guard let font = cairo_get_scaled_font(context), cairo_scaled_font_status(font) == CAIRO_STATUS_SUCCESS else { return nil }
        guard text.utf8.count <= longest else { return TextRun(text, font: font, context: context) }
        let key = Key(font: font, text: text)
        lock.lock()
        if let run = young[key] {
            lock.unlock()
            return run
        }
        let earlier = old[key]
        lock.unlock()
        let run = earlier ?? TextRun(text, font: font, context: context)
        lock.lock()
        if young.count >= limit {
            for key in old.keys { cairo_scaled_font_destroy(key.font) }
            old = young
            young = [:]
        }
        if young.updateValue(run, forKey: key) == nil { cairo_scaled_font_reference(font) }
        lock.unlock()
        return run
    }
}

extension CairoDrawing {
    /// Text advance/height for `text` in the context's current font.
    public static func extents(_ context: OpaquePointer, _ text: String) -> cairo_text_extents_t {
        TextRuns.run(text, context)?.extents ?? cairo_text_extents_t()
    }

    public static func showText(_ context: OpaquePointer, _ text: String, x: Double, y: Double) {
        TextRuns.run(text, context)?.draw(context, x: x, y: y)
    }

    /// Where each Character of `text` starts, and the end of the last one.
    public static func offsets(_ context: OpaquePointer, _ text: String) -> [Double] {
        guard let run = TextRuns.run(text, context) else { return [0] }
        var result: [Double] = [0]
        result.reserveCapacity(text.utf8.count + 1)
        if case .glyphs(let glyphs) = run.content {
            var scalars = 0
            for character in text {
                scalars += character.unicodeScalars.count
                result.append(scalars < glyphs.count ? glyphs[scalars].x : run.extents.x_advance)
            }
        } else {
            // Letters join and change places: only a prefix as a whole has a width.
            var prefix = ""
            for character in text {
                prefix.append(character)
                result.append(max(result[result.count - 1], extents(context, prefix).x_advance))
            }
        }
        return result
    }

    /// `text`, cut with an ellipsis when it is wider than `width`; "" when
    /// not even that fits.
    public static func fitted(_ context: OpaquePointer, _ text: String, width: Double) -> String {
        guard extents(context, text).x_advance > width else { return text }
        let text = text.prefix(256)
        let room = width - extents(context, "…").x_advance
        let count = offsets(context, String(text)).lastIndex { $0 <= room } ?? 0
        return count > 0 ? text.prefix(count) + "…" : ""
    }
}
