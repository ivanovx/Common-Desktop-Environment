import CCairo
import Foundation
import MotifGraphics

/// Measuring and breaking text without a window at hand.
public enum TextLayout {
    /// Measuring only, on the X thread.
    nonisolated(unsafe) private static let context: OpaquePointer? = {
        guard let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 1, 1) else { return nil }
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
        if width(text, size: size, bold: bold) <= Double(limit) { return text }
        let characters = Array(text)
        var low = 0, high = characters.count
        while low < high {
            let middle = (low + high + 1) / 2
            if width(String(characters[..<middle]) + "…", size: size, bold: bold) <= Double(limit) {
                low = middle
            } else {
                high = middle - 1
            }
        }
        return String(characters[..<low]) + "…"
    }

    /// Breaks at spaces and punctuation, inside a word only when it is too
    /// long for a line of its own. The last line is shortened to fit.
    public static func wrap(_ text: String, width limit: Int, size: Double, bold: Bool = false, lines: Int) -> [String] {
        var result: [String] = []
        var rest = Array(text)
        while result.count < lines - 1, width(String(rest), size: size, bold: bold) > Double(limit) {
            var low = 1, high = rest.count
            while low < high {
                let middle = (low + high + 1) / 2
                if width(String(rest[..<middle]), size: size, bold: bold) <= Double(limit) { low = middle } else {
                    high = middle - 1
                }
            }
            let cut = rest[..<low].lastIndex { " -_.,".contains($0) }.map { $0 + 1 } ?? low
            let end = cut > low / 3 ? cut : low
            result.append(String(rest[..<end]).trimmingCharacters(in: .whitespaces))
            rest.removeFirst(end)
        }
        result.append(fit(String(rest).trimmingCharacters(in: .whitespaces), width: limit, size: size, bold: bold))
        return result
    }
}
