import CDEWork
import CCairo
import Foundation
import MotifTheme

/// Small Cairo vocabulary shared by every painter (decorations, controls,
/// front panel). Pure client-side drawing: safe on worker threads as long
/// as each thread uses its own context.
public enum CairoDrawing {
    /// The size of an image surface as it is painted: in logical pixels when
    /// it carries a device scale.
    public static func imageSize(_ surface: OpaquePointer) -> (width: Double, height: Double) {
        var x = 1.0, y = 1.0
        cairo_surface_get_device_scale(surface, &x, &y)
        return (Double(cairo_image_surface_get_width(surface)) / x, Double(cairo_image_surface_get_height(surface)) / y)
    }

    /// Keeps the drawing inside `rects` until the context is restored.
    public static func clip(_ context: OpaquePointer, to rects: [PixelRect]) {
        cairo_new_path(context)
        for rect in rects { cairo_rectangle(context, Double(rect.x), Double(rect.y), Double(rect.width), Double(rect.height)) }
        cairo_clip(context)
    }

    @inline(__always)
    public static func setSource(_ context: OpaquePointer, _ color: RGBColor) {
        cairo_set_source_rgb(context, color.red, color.green, color.blue)
    }

    /// Runs `body` with antialiasing off. Motif edges are 1px and 2px lines
    /// on whole pixels: without coverage computation Cairo fills them much
    /// faster, and they stay sharp.
    @inline(__always)
    public static func crisp(_ context: OpaquePointer, _ body: () -> Void) {
        let previous = cairo_get_antialias(context)
        cairo_set_antialias(context, CAIRO_ANTIALIAS_NONE)
        body()
        cairo_set_antialias(context, previous)
    }

    public static func fill(_ context: OpaquePointer, _ rect: PixelRect, _ color: RGBColor) {
        guard !rect.isEmpty else { return }
        crisp(context) {
            setSource(context, color)
            cairo_rectangle(context, Double(rect.x), Double(rect.y), Double(rect.width), Double(rect.height))
            cairo_fill(context)
        }
    }

    /// Fills the current path, or `rect`, with a vertical two-stop gradient.
    public static func verticalGradient(_ context: OpaquePointer, top: Double, bottom: Double,
                                        from start: RGBColor, to end: RGBColor, preserve: Bool = false) {
        guard let gradient = ThemeCache.shared.verticalGradient(
            top: top, bottom: bottom, from: start, to: end) else { return }
        cairo_set_source(context, gradient)
        if preserve { cairo_fill_preserve(context) } else { cairo_fill(context) }
    }

    /// Fills the current path with a vertical multi-stop gradient.
    public static func verticalGradient(_ context: OpaquePointer, top: Double, bottom: Double,
                                        stops: [GradientStop]) {
        guard let gradient = ThemeCache.shared.verticalGradient(top: top, bottom: bottom, stops: stops) else { return }
        cairo_set_source(context, gradient)
        cairo_fill(context)
    }

    /// Motif 3D frame of `thickness` pixels inside `rect`: top and left in
    /// the top shadow, bottom and right in the bottom shadow (swapped when
    /// sunken). The edges meet on the diagonal, as XmeDrawShadows draws them.
    public static func bevel(_ context: OpaquePointer, _ rect: PixelRect, thickness: Int = 2,
                             colors: BevelColors, sunken: Bool = false) {
        let thickness = min(thickness, rect.width / 2, rect.height / 2)
        guard thickness > 0 else { return }
        let (light, dark) = sunken ? (colors.bottomShadow, colors.topShadow) : (colors.topShadow, colors.bottomShadow)
        crisp(context) {
            for line in 0..<thickness {
                cairo_rectangle(context, Double(rect.x), Double(rect.y + line), Double(rect.width - line), 1)
                cairo_rectangle(context, Double(rect.x + line), Double(rect.y), 1, Double(rect.height - line))
            }
            setSource(context, light)
            cairo_fill(context)
            for line in 0..<thickness {
                cairo_rectangle(context, Double(rect.x + line + 1), Double(rect.maxY - 1 - line),
                                Double(rect.width - line - 1), 1)
                cairo_rectangle(context, Double(rect.maxX - 1 - line), Double(rect.y + line + 1),
                                1, Double(rect.height - line - 1))
            }
            setSource(context, dark)
            cairo_fill(context)
        }
    }

    /// Covers `rect` with every other pixel of `color`: the stipple Motif
    /// lays over insensitive widgets.
    public static func stipple(_ context: OpaquePointer, _ rect: PixelRect, _ color: RGBColor) {
        guard !rect.isEmpty, let mask = ThemeCache.shared.stipple else { return }
        cairo_save(context)
        cairo_rectangle(context, Double(rect.x), Double(rect.y), Double(rect.width), Double(rect.height))
        cairo_clip(context)
        setSource(context, color)
        cairo_mask(context, mask)
        cairo_restore(context)
    }

    /// The area `context` may still change (its clip), in whole pixels.
    public static func clipBounds(_ context: OpaquePointer) -> PixelRect {
        var x1 = 0.0, y1 = 0.0, x2 = 0.0, y2 = 0.0
        cairo_clip_extents(context, &x1, &y1, &x2, &y2)
        let left = Int(x1.rounded(.down)), top = Int(y1.rounded(.down))
        return PixelRect(x: left, y: top, width: Int(x2.rounded(.up)) - left, height: Int(y2.rounded(.up)) - top)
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

    /// Selects the cached face `family` at `size` points.
    public static func font(_ context: OpaquePointer, _ family: String = "Sans", size: Double, bold: Bool = false) {
        CairoFonts.select(context, family, bold: bold)
        cairo_set_font_size(context, size)
    }
}

/// Runs independent rasterization jobs, in parallel when that pays off.
///
/// Parallel work has a fixed cost (waking worker threads, joining them). For a single small job, e.g. one title bar after a focus
/// change, running inline is faster; for many frames, or large ones, the
/// work is spread over some cores.
public enum ParallelRaster {
    /// Below this many pixels in total the batch runs on the calling thread.
    public static let parallelThreshold = 96 * 1024

    public static func perform(_ count: Int, pixels: Int, _ work: (Int) -> Void) {
        guard count > 0 else { return }
        if count == 1 || pixels < parallelThreshold {
            for index in 0..<count { work(index) }
        } else {
            // Each job touches only its own raster; the caller guarantees that.
            BackgroundWork.parallel(count, work)
        }
    }
}
