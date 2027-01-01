import CCairo
import MotifGraphics

/// Seven-segment glyphs drawn as Cairo paths, so the LCD look needs no font.
public enum SevenSegment {
    public static let digitWidth = 9.0
    public static let digitHeight = 17.0
    public static let thickness = 2.2
    public static let spacing = 2.0
    public static let colonWidth = 4.0

    //  a
    // f b
    //  g
    // e c
    //  d
    private static let segments: [Character: String] = [
        "0": "abcdef", "1": "bc", "2": "abdeg", "3": "abcdg", "4": "bcfg",
        "5": "acdfg", "6": "acdefg", "7": "abc", "8": "abcdefg", "9": "abcdfg",
    ]

    public static func width(of text: String) -> Double {
        let advances = text.map { $0 == ":" ? colonWidth : digitWidth }
        return advances.reduce(0, +) + spacing * Double(max(0, advances.count - 1))
    }

    /// Adds the lit segments of `text` and fills them with the current source.
    public static func draw(_ text: String, in context: OpaquePointer, x: Double, y: Double) {
        var cursor = x
        for character in text {
            if character == ":" {
                let size = thickness
                let left = cursor + (colonWidth - size) / 2
                cairo_rectangle(context, left, y + digitHeight * 0.30 - size / 2, size, size)
                cairo_rectangle(context, left, y + digitHeight * 0.72 - size / 2, size, size)
                cursor += colonWidth + spacing
                continue
            }
            for segment in segments[character] ?? "" {
                addSegment(segment, context: context, x: cursor, y: y)
            }
            cursor += digitWidth + spacing
        }
        cairo_fill(context)
    }

    private static func addSegment(_ name: Character, context: OpaquePointer, x: Double, y: Double) {
        let w = digitWidth, h = digitHeight, t = thickness, gap = 0.5
        let half = h / 2
        // Bevelled ends make adjacent segments meet like real LCD cells.
        func horizontal(x: Double, y: Double) {
            let b = t / 2
            cairo_move_to(context, x + b + gap, y)
            cairo_line_to(context, x + w - b - gap, y)
            cairo_line_to(context, x + w - gap, y + b)
            cairo_line_to(context, x + w - b - gap, y + t)
            cairo_line_to(context, x + b + gap, y + t)
            cairo_line_to(context, x + gap, y + b)
            cairo_close_path(context)
        }
        func vertical(x: Double, y: Double, length: Double) {
            let b = t / 2
            cairo_move_to(context, x + b, y + gap)
            cairo_line_to(context, x + t, y + b + gap)
            cairo_line_to(context, x + t, y + length - b)
            cairo_line_to(context, x + b, y + length)
            cairo_line_to(context, x, y + length - b)
            cairo_line_to(context, x, y + b + gap)
            cairo_close_path(context)
        }
        switch name {
        case "a": horizontal(x: x, y: y)
        case "g": horizontal(x: x, y: y + half - t / 2)
        case "d": horizontal(x: x, y: y + h - t)
        case "f": vertical(x: x, y: y + gap, length: half - gap)
        case "b": vertical(x: x + w - t, y: y + gap, length: half - gap)
        case "e": vertical(x: x, y: y + half, length: half - gap)
        case "c": vertical(x: x + w - t, y: y + half, length: half - gap)
        default: break
        }
    }
}
