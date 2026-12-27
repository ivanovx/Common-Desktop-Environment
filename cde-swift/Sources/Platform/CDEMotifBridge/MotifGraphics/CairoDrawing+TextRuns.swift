import CCairo
import Foundation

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
