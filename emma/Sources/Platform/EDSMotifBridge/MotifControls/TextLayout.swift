import CCairo
import Foundation
import MotifGraphics
import MotifX11

/// Measuring and breaking text without a window at hand.
public enum TextLayout {
    /// Measuring only, on the X thread.
    nonisolated(unsafe) private static let context: OpaquePointer? = {
        guard let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 1, 1) else { return nil }
        // Hinted widths depend on the size in real pixels.
        cairo_surface_set_device_scale(surface, Double(DisplayScale.factor), Double(DisplayScale.factor))
        defer { cairo_surface_destroy(surface) } // the context keeps a reference
        return cairo_create(surface)
    }()

    public static func width(_ text: String, size: Double, bold: Bool = false, family: String = ControlStyle.standard.fontFamily) -> Double {
        guard let context, !text.isEmpty else { return 0 }
        CairoDrawing.font(context, family, size: size, bold: bold)
        return CairoDrawing.extents(context, text).x_advance
    }

    /// Shortens the text with an ellipsis until it fits.
    public static func fit(_ text: String, width limit: Int, size: Double, bold: Bool = false) -> String {
        guard let context else { return text }
        CairoDrawing.font(context, ControlStyle.standard.fontFamily, size: size, bold: bold)
        let cut = CairoDrawing.fitted(context, text, width: Double(limit))
        return cut.isEmpty && !text.isEmpty ? "…" : cut
    }

    /// Breaks at spaces and punctuation, inside a word only when it is too
    /// long for a line of its own. The last line is shortened to fit.
    public static func wrap(_ text: String, width limit: Int, size: Double, bold: Bool = false, lines: Int) -> [String] {
        guard let context else { return [text] }
        CairoDrawing.font(context, ControlStyle.standard.fontFamily, size: size, bold: bold)
        // Measured once, whatever the number of lines.
        let offsets = CairoDrawing.offsets(context, text), characters = Array(text)
        let limit = Double(limit)
        var result: [String] = [], start = 0
        func line(_ range: Range<Int>) -> String { String(characters[range]).trimmingCharacters(in: .whitespaces) }
        while result.count < lines - 1, offsets[characters.count] - offsets[start] > limit {
            var end = start + 1
            while end < characters.count, offsets[end + 1] - offsets[start] <= limit { end += 1 }
            if let space = characters[start..<end].lastIndex(where: { " -_.,".contains($0) }), space + 1 - start > (end - start) / 3 {
                end = space + 1
            }
            result.append(line(start..<end))
            start = end
        }
        result.append(fit(line(start..<characters.count), width: Int(limit), size: size, bold: bold))
        return result
    }
}
