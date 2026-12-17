import CCairo
import Foundation
import MotifTheme

/// Small Cairo vocabulary shared by every painter (decorations, controls,
/// front panel). Pure client-side drawing: safe on worker threads as long
/// as each thread uses its own context.
public enum CairoDrawing {
    @inline(__always)
    public static func setSource(_ context: OpaquePointer, _ color: RGBColor) {
        cairo_set_source_rgb(context, color.red, color.green, color.blue)
    }

    public static func fill(_ context: OpaquePointer, _ rect: PixelRect, _ color: RGBColor) {
        setSource(context, color)
        cairo_rectangle(context, Double(rect.x), Double(rect.y), Double(rect.width), Double(rect.height))
        cairo_fill(context)
    }

    /// Fills the current path, or `rect`, with a vertical two-stop gradient.
    public static func verticalGradient(_ context: OpaquePointer, top: Double, bottom: Double,
                                        from start: RGBColor, to end: RGBColor, preserve: Bool = false) {
        guard let gradient = cairo_pattern_create_linear(0, top, 0, bottom) else { return }
        cairo_pattern_add_color_stop_rgb(gradient, 0, start.red, start.green, start.blue)
        cairo_pattern_add_color_stop_rgb(gradient, 1, end.red, end.green, end.blue)
        cairo_set_source(context, gradient)
        if preserve { cairo_fill_preserve(context) } else { cairo_fill(context) }
        cairo_pattern_destroy(gradient)
    }

    /// Fills the current path with a vertical multi-stop gradient.
    public static func verticalGradient(_ context: OpaquePointer, top: Double, bottom: Double,
                                        stops: [GradientStop]) {
        guard let gradient = cairo_pattern_create_linear(0, top, 0, bottom) else { return }
        for stop in stops {
            cairo_pattern_add_color_stop_rgb(gradient, stop.offset,
                                             stop.color.red, stop.color.green, stop.color.blue)
        }
        cairo_set_source(context, gradient)
        cairo_fill(context)
        cairo_pattern_destroy(gradient)
    }

    public static func roundedRectangle(_ context: OpaquePointer, x: Double, y: Double,
                                        width: Double, height: Double, radius: Double) {
        cairo_new_sub_path(context)
        cairo_arc(context, x + width - radius, y + radius, radius, -Double.pi / 2, 0)
        cairo_arc(context, x + width - radius, y + height - radius, radius, 0, Double.pi / 2)
        cairo_arc(context, x + radius, y + height - radius, radius, Double.pi / 2, Double.pi)
        cairo_arc(context, x + radius, y + radius, radius, Double.pi, 3 * Double.pi / 2)
        cairo_close_path(context)
    }

    public static func roundedTopRectangle(_ context: OpaquePointer, x: Double, y: Double,
                                           width: Double, height: Double, radius: Double) {
        cairo_new_sub_path(context)
        cairo_move_to(context, x, y + height)
        cairo_line_to(context, x, y + radius)
        cairo_arc(context, x + radius, y + radius, radius, Double.pi, 3 * Double.pi / 2)
        cairo_arc(context, x + width - radius, y + radius, radius, -Double.pi / 2, 0)
        cairo_line_to(context, x + width, y + height)
        cairo_close_path(context)
    }

    /// Text advance/height for `text` in the context's current font.
    public static func extents(_ context: OpaquePointer, _ text: String) -> cairo_text_extents_t {
        var extents = cairo_text_extents_t()
        text.withCString { cairo_text_extents(context, $0, &extents) }
        return extents
    }

    public static func showText(_ context: OpaquePointer, _ text: String, x: Double, y: Double) {
        cairo_move_to(context, x, y)
        text.withCString { cairo_show_text(context, $0) }
    }

    /// Selects the cached face `family` at `size` points.
    public static func font(_ context: OpaquePointer, _ family: String = "Sans", size: Double, bold: Bool = false) {
        CairoFonts.select(context, family, bold: bold)
        cairo_set_font_size(context, size)
    }
}

/// Runs independent rasterization jobs, in parallel when that pays off.
///
/// DispatchQueue.concurrentPerform has a fixed cost (waking worker threads,
/// joining them). For a single small job, e.g. one title bar after a focus
/// change, running inline is faster; for many frames, or large ones, the
/// work is spread over all cores.
public enum ParallelRaster {
    /// Below this many pixels in total the batch runs on the calling thread.
    public static var parallelThreshold = 96 * 1024

    public static func perform(_ count: Int, pixels: Int, _ work: (Int) -> Void) {
        guard count > 0 else { return }
        if count == 1 || pixels < parallelThreshold {
            for index in 0..<count { work(index) }
        } else {
            DispatchQueue.concurrentPerform(iterations: count, execute: work)
        }
    }
}
