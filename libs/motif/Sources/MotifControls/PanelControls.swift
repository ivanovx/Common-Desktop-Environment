import CCairo
import MotifGraphics
import MotifTheme

/// Colors of the panel's Launch button (JDS orange by default).
public struct LaunchButtonStyle: Sendable {
    public var top = RGBColor(hex: 0xF8A653)
    public var middle = RGBColor(hex: 0xE4721E)
    public var bottom = RGBColor(hex: 0xB4500D)
    public var pressedTop = RGBColor(hex: 0xC9600F)
    public var pressedBottom = RGBColor(hex: 0x9A430A)
    public var border = RGBColor(hex: 0x7A3407)
    public var text = RGBColor(hex: 0xFFFFFF)
    public var textShadow = RGBColor(hex: 0x6B2C05)
    /// Horizontal reach of the S-shaped right edge.
    public var curve = 20.0
    public var fontFamily = "Sans"
    public var fontSize = 13.0

    public init() {}

    public static let standard = LaunchButtonStyle()

    /// Vertical gradient of the released button.
    public var faceStops: [GradientStop] {
        [GradientStop(0, top), GradientStop(0.48, middle), GradientStop(1, bottom)]
    }
}

/// Colors of the two-line LCD clock: dark segments on the orange of the
/// Launch button.
public struct LCDClockStyle: Sendable {
    public var backgroundStops = LaunchButtonStyle.standard.faceStops
    public var border = LaunchButtonStyle.standard.border
    public var segment = RGBColor(hex: 0x2A1203)
    public var unlitAlpha = 0.10
    public var date = RGBColor(hex: 0xFFFFFF)
    public var dateShadow = RGBColor(hex: 0x6B2C05)
    public var fontFamily = "Sans"
    public var dateFontSize = 9.5

    public init() {}

    public static let standard = LCDClockStyle()
}

/// Colors of the panel bar and its buttons: the blue of the window frames.
public struct PanelStyle: Sendable {
    /// Same gradient as the active title bar.
    public var barStops = WindowPalette.active.titleStops
    public var buttonStops = [
        GradientStop(0, 0x6BA7FF), GradientStop(0.12, 0x4A8FFB), GradientStop(0.55, 0x3A7CF0),
        GradientStop(1, 0x2C68DC),
    ]
    /// Active window, current workspace, pressed button: sunken and darker.
    public var activeStops = [
        GradientStop(0, 0x123A94), GradientStop(0.18, 0x1A479F), GradientStop(1, 0x2257BE),
    ]
    public var buttonBorder = RGBColor(hex: 0x0A3DA8)
    public var text = RGBColor(hex: 0xFFFFFF)
    public var textShadow = RGBColor(hex: 0x0F2F7A)
    public var fontFamily = "Sans"
    public var fontSize = 11.0

    public init() {}

    public static let standard = PanelStyle()
}

/// Panel widgets shared by the window manager's built-in front panel and
/// the standalone dtpanel: both draw them with these functions, so they
/// look identical.
public enum PanelControls {
    // MARK: Bar and buttons

    /// Background of the whole panel.
    public static func bar(_ context: OpaquePointer, _ rect: PixelRect, style: PanelStyle = .standard) {
        cairo_rectangle(context, Double(rect.x), Double(rect.y), Double(rect.width), Double(rect.height))
        CairoDrawing.verticalGradient(context, top: Double(rect.y), bottom: Double(rect.maxY), stops: style.barStops)
    }

    /// Task, launcher or workspace button. The label is centered, or starts
    /// after `leading` pixels (icon column), and is cut with an ellipsis so
    /// it never leaves the button; `trailing` is kept free for an arrow.
    public static func button(_ context: OpaquePointer, _ rect: PixelRect, label: String = "", active: Bool,
                              leading: Int = 0, trailing: Int = 0, centered: Bool = true,
                              style: PanelStyle = .standard) {
        guard rect.width > 2, rect.height > 2 else { return }
        let x = Double(rect.x)
        let y = Double(rect.y)
        let width = Double(rect.width)
        let height = Double(rect.height)
        CairoDrawing.roundedRectangle(context, x: x + 0.5, y: y + 0.5, width: width - 1, height: height - 1,
                                      radius: 3)
        CairoDrawing.verticalGradient(context, top: y, bottom: y + height,
                                      stops: active ? style.activeStops : style.buttonStops)
        CairoDrawing.roundedRectangle(context, x: x + 0.5, y: y + 0.5, width: width - 1, height: height - 1,
                                      radius: 3)
        cairo_set_line_width(context, 1)
        CairoDrawing.setSource(context, style.buttonBorder)
        cairo_stroke(context)
        guard !label.isEmpty else { return }

        CairoDrawing.font(context, style.fontFamily, size: style.fontSize, bold: active)
        let available = width - 8 - Double(leading + trailing)
        let text = fitted(context, label, width: available)
        guard !text.isEmpty else { return }
        let advance = CairoDrawing.extents(context, text).x_advance
        let slack = centered ? max(0, (available - advance) / 2) : 0
        let textX = (x + 4 + Double(leading) + slack).rounded()
        let baseline = (y + height / 2 + style.fontSize * 0.36).rounded()
        CairoDrawing.setSource(context, style.textShadow)
        CairoDrawing.showText(context, text, x: textX + 1, y: baseline + 1)
        CairoDrawing.setSource(context, style.text)
        CairoDrawing.showText(context, text, x: textX, y: baseline)
    }

    public enum ArrowDirection {
        case up, down, left, right
    }

    /// Small filled arrow centered at (`x`, `y`).
    public static func arrow(_ context: OpaquePointer, x: Double, y: Double, _ direction: ArrowDirection,
                             size: Double = 3.5, style: PanelStyle = .standard) {
        let points: [(Double, Double)]
        switch direction {
        case .up: points = [(-size, size / 2), (size, size / 2), (0, -size / 2)]
        case .down: points = [(-size, -size / 2), (size, -size / 2), (0, size / 2)]
        case .left: points = [(size / 2, -size), (size / 2, size), (-size / 2, 0)]
        case .right: points = [(-size / 2, -size), (-size / 2, size), (size / 2, 0)]
        }
        cairo_new_path(context)
        for point in points { cairo_line_to(context, x + point.0, y + point.1) }
        cairo_close_path(context)
        CairoDrawing.setSource(context, style.text)
        cairo_fill(context)
    }

    /// Longest prefix of `text` that fits `width`, with an ellipsis if cut.
    static func fitted(_ context: OpaquePointer, _ text: String, width: Double) -> String {
        guard CairoDrawing.extents(context, text).x_advance > width else { return text }
        let characters = Array(text.prefix(256))
        var low = 0
        var high = characters.count
        // Invariant: `low` characters plus the ellipsis fit (or low is 0).
        while low < high {
            let middle = (low + high + 1) / 2
            if CairoDrawing.extents(context, String(characters[..<middle]) + "…").x_advance <= width {
                low = middle
            } else {
                high = middle - 1
            }
        }
        if low > 0 { return String(characters[..<low]) + "…" }
        // Too narrow even for "X…": the first letter alone, if it fits.
        let first = String(characters.prefix(1))
        return CairoDrawing.extents(context, first).x_advance <= width ? first : ""
    }

    // MARK: Launch button

    /// Path of the Launch button: straight left edge, and a right edge that
    /// sweeps in an S from the top shoulder down to the bottom corner.
    public static func launchButtonPath(_ context: OpaquePointer, _ rect: PixelRect,
                                        style: LaunchButtonStyle = .standard) {
        let x = Double(rect.x)
        let y = Double(rect.y)
        let right = Double(rect.maxX)
        let bottom = Double(rect.maxY)
        let height = bottom - y
        let curve = style.curve
        cairo_new_path(context)
        cairo_move_to(context, x, y)
        cairo_line_to(context, right - curve, y)
        cairo_curve_to(context,
                       right - curve * 0.30, y,
                       right - curve * 0.62, y + height,
                       right, bottom)
        cairo_line_to(context, x, bottom)
        cairo_close_path(context)
    }

    /// Width the button needs for `label` plus the arrow and the curve.
    public static func launchButtonWidth(_ context: OpaquePointer, label: String,
                                         style: LaunchButtonStyle = .standard) -> Int {
        selectLaunchFont(context, style: style)
        let extents = CairoDrawing.extents(context, label)
        return Int((12 + extents.x_advance + 14 + style.curve * 0.8).rounded(.up))
    }

    public static func launchButton(_ context: OpaquePointer, _ rect: PixelRect, label: String,
                                    pressed: Bool, style: LaunchButtonStyle = .standard) {
        let y = Double(rect.y)
        let bottom = Double(rect.maxY)
        launchButtonPath(context, rect, style: style)
        if let gradient = cairo_pattern_create_linear(0, y, 0, bottom) {
            let top = pressed ? style.pressedTop : style.top
            let end = pressed ? style.pressedBottom : style.bottom
            cairo_pattern_add_color_stop_rgb(gradient, 0, top.red, top.green, top.blue)
            if !pressed {
                cairo_pattern_add_color_stop_rgb(gradient, 0.48, style.middle.red, style.middle.green,
                                                 style.middle.blue)
            }
            cairo_pattern_add_color_stop_rgb(gradient, 1, end.red, end.green, end.blue)
            cairo_set_source(context, gradient)
            cairo_fill_preserve(context)
            cairo_pattern_destroy(gradient)
        }
        // Gloss on the upper half, clipped to the button shape.
        if !pressed {
            cairo_save(context)
            cairo_clip_preserve(context)
            cairo_rectangle(context, Double(rect.x), y, Double(rect.width), (bottom - y) * 0.46)
            cairo_set_source_rgba(context, 1, 1, 1, 0.18)
            cairo_fill(context)
            cairo_restore(context)
        }
        cairo_set_line_width(context, 1)
        CairoDrawing.setSource(context, style.border)
        cairo_stroke(context)
        // Light inner edge along the top and the left.
        cairo_set_source_rgba(context, 1, 1, 1, pressed ? 0.12 : 0.45)
        cairo_move_to(context, Double(rect.x) + 0.5, bottom - 1)
        cairo_line_to(context, Double(rect.x) + 0.5, y + 1.5)
        cairo_line_to(context, Double(rect.maxX) - style.curve - 1, y + 1.5)
        cairo_stroke(context)

        selectLaunchFont(context, style: style)
        let extents = CairoDrawing.extents(context, label)
        let shift = pressed ? 1.0 : 0
        let textX = Double(rect.x) + 12 + shift
        let baseline = (y + (bottom - y) / 2 + style.fontSize * 0.36).rounded() + shift
        CairoDrawing.setSource(context, style.textShadow)
        CairoDrawing.showText(context, label, x: textX + 1, y: baseline + 1)
        CairoDrawing.setSource(context, style.text)
        CairoDrawing.showText(context, label, x: textX, y: baseline)
        // Small up arrow: the menu opens upwards.
        let arrowX = textX + extents.x_advance + 5
        let arrowY = baseline - style.fontSize * 0.30
        cairo_move_to(context, arrowX, arrowY + 2)
        cairo_line_to(context, arrowX + 6, arrowY + 2)
        cairo_line_to(context, arrowX + 3, arrowY - 2)
        cairo_close_path(context)
        cairo_fill(context)
    }

    private static func selectLaunchFont(_ context: OpaquePointer, style: LaunchButtonStyle) {
        style.fontFamily.withCString {
            cairo_select_font_face(context, $0, CAIRO_FONT_SLANT_ITALIC, CAIRO_FONT_WEIGHT_BOLD)
        }
        cairo_set_font_size(context, style.fontSize)
    }

    // MARK: LCD clock

    /// Width needed by the clock for `time` and `date`.
    public static func lcdClockWidth(_ context: OpaquePointer, time: String, date: String,
                                     style: LCDClockStyle = .standard) -> Int {
        CairoDrawing.font(context, style.fontFamily, size: style.dateFontSize)
        let dateWidth = CairoDrawing.extents(context, date).x_advance
        return Int((max(SevenSegment.width(of: time), dateWidth) + 14).rounded(.up))
    }

    /// Time as a seven-segment read-out on the first line, the date below.
    public static func lcdClock(_ context: OpaquePointer, _ rect: PixelRect, time: String, date: String,
                                style: LCDClockStyle = .standard) {
        let x = Double(rect.x)
        let width = Double(rect.width)
        let height = Double(rect.height)
        CairoDrawing.roundedRectangle(context, x: x + 0.5, y: Double(rect.y) + 0.5, width: width - 1,
                                      height: height - 1, radius: 3)
        CairoDrawing.verticalGradient(context, top: Double(rect.y), bottom: Double(rect.maxY),
                                      stops: style.backgroundStops)
        CairoDrawing.roundedRectangle(context, x: x + 0.5, y: Double(rect.y) + 0.5, width: width - 1,
                                      height: height - 1, radius: 3)
        cairo_set_line_width(context, 1)
        CairoDrawing.setSource(context, style.border)
        cairo_stroke(context)
        let digitsWidth = SevenSegment.width(of: time)
        let originX = (x + (width - digitsWidth) / 2).rounded()
        let digitsTop = (Double(rect.y) + max(3, (height - SevenSegment.digitHeight - 14) / 2)).rounded()
        // Unlit segments first, faintly, like a real LCD panel.
        cairo_set_source_rgba(context, style.segment.red, style.segment.green, style.segment.blue,
                              style.unlitAlpha)
        SevenSegment.draw(String(time.map { $0 == ":" ? ":" : "8" }), in: context, x: originX, y: digitsTop)
        CairoDrawing.setSource(context, style.segment)
        SevenSegment.draw(time, in: context, x: originX, y: digitsTop)

        CairoDrawing.font(context, style.fontFamily, size: style.dateFontSize)
        let extents = CairoDrawing.extents(context, date)
        let dateX = (x + (width - extents.x_advance) / 2).rounded()
        let baseline = digitsTop + SevenSegment.digitHeight + 12
        CairoDrawing.setSource(context, style.dateShadow)
        CairoDrawing.showText(context, date, x: dateX + 1, y: baseline + 1)
        CairoDrawing.setSource(context, style.date)
        CairoDrawing.showText(context, date, x: dateX, y: baseline)
    }
}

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
