import CCairo
import CX11
import Foundation
import MotifControls
import MotifGraphics
import MotifTheme

/// Рисуване за файловия изглед: правоъгълници, 3D рамки, текст и икони.
/// Картината се прави с Cairo в паметта (UTF-8 имена, гладък текст) и се
/// качва в прозореца от `present(_:)`.
final class XCanvas {
    private let context: AppContext
    let window: Window
    private let raster = RasterSurface()
    private(set) var cairo: OpaquePointer?

    static let fontSize = 11.0

    init(context: AppContext, window: Window, width: Int, height: Int) {
        self.context = context
        self.window = window
        context.blitter.share(raster)
        resizeBuffer(width: width, height: height)
    }

    deinit { if let cairo { cairo_destroy(cairo) } }

    func resizeBuffer(width: Int, height: Int) {
        if let cairo { cairo_destroy(cairo) }
        cairo = nil
        guard raster.prepare(width: max(width, 1), height: max(height, 1)), let surface = raster.surface else { return }
        cairo = cairo_create(surface)
    }

    /// Преди рисуване: сървърът може още да чете предишната картина.
    func begin() { context.blitter.finishUploads() }

    /// Качва само нарисуваните правоъгълници.
    func present(_ rects: [PixelRect]) {
        guard let surface = raster.surface else { return }
        cairo_surface_flush(surface)
        for rect in rects { context.blitter.put(raster, rect: rect, to: window) }
    }

    /// Част от прозореца се е открила: картината е готова, само се качва.
    func present(_ rect: PixelRect) { context.blitter.put(raster, rect: rect, to: window) }

    // MARK: Примитиви

    private func color(_ c: RGB) {
        if let cairo { CairoDrawing.setSource(cairo, RGBColor(hex: c.value)) }
    }

    func fill(_ r: Rect, _ c: RGB) {
        guard let cairo, r.width > 0, r.height > 0 else { return }
        color(c)
        cairo_rectangle(cairo, Double(r.x), Double(r.y), Double(r.width), Double(r.height))
        cairo_fill(cairo)
    }

    func line(_ x1: Int, _ y1: Int, _ x2: Int, _ y2: Int, _ c: RGB) {
        guard let cairo else { return }
        color(c)
        cairo_set_line_width(cairo, 1)
        cairo_set_line_cap(cairo, CAIRO_LINE_CAP_SQUARE)
        cairo_move_to(cairo, Double(x1) + 0.5, Double(y1) + 0.5)
        cairo_line_to(cairo, Double(x2) + 0.5, Double(y2) + 0.5)
        cairo_stroke(cairo)
    }

    func triangle(_ p: [(Int, Int)], _ c: RGB) {
        guard let cairo, p.count == 3 else { return }
        color(c)
        cairo_move_to(cairo, Double(p[0].0), Double(p[0].1))
        cairo_line_to(cairo, Double(p[1].0), Double(p[1].1))
        cairo_line_to(cairo, Double(p[2].0), Double(p[2].1))
        cairo_close_path(cairo)
        cairo_fill(cairo)
    }

    /// CDE „shadow“ рамка: издигната (raised) или вдлъбната (sunken).
    func bevel(_ r: Rect, base: RGB, raised: Bool, thickness: Int = 2) {
        let hi = raised ? base.lighter : base.darker
        let lo = raised ? base.darker : base.lighter
        for i in 0..<thickness {
            line(r.x + i, r.y + i, r.maxX - 1 - i, r.y + i, hi)
            line(r.x + i, r.y + i, r.x + i, r.maxY - 1 - i, hi)
            line(r.x + i, r.maxY - 1 - i, r.maxX - 1 - i, r.maxY - 1 - i, lo)
            line(r.maxX - 1 - i, r.y + i, r.maxX - 1 - i, r.maxY - 1 - i, lo)
        }
    }

    /// Прозрачен правоъгълник с рамка (избиране с влачене).
    func band(_ r: Rect, _ c: RGB) {
        guard let cairo else { return }
        let color = RGBColor(hex: c.value)
        cairo_rectangle(cairo, Double(r.x) + 0.5, Double(r.y) + 0.5, Double(r.width - 1), Double(r.height - 1))
        cairo_set_source_rgba(cairo, color.red, color.green, color.blue, 0.25)
        cairo_fill_preserve(cairo)
        CairoDrawing.setSource(cairo, color)
        cairo_set_line_width(cairo, 1)
        cairo_stroke(cairo)
    }

    /// Ограничава рисуването в `rects`, докато трае `body`.
    func clipped(to rects: [PixelRect], _ body: () -> Void) {
        guard let cairo else { return }
        cairo_save(cairo)
        CairoDrawing.clip(cairo, to: rects)
        body()
        cairo_restore(cairo)
    }

    func icon(_ key: String, x: Int, y: Int, size: Int, opacity: Double = 1) {
        guard let cairo, let image = context.icon(key, size: size) else { return }
        cairo_set_source_surface(cairo, image, Double(x), Double(y))
        cairo_paint_with_alpha(cairo, opacity)
    }

    // MARK: Текст

    func textWidth(_ s: String) -> Int { Int(TextLayout.width(s, size: Self.fontSize).rounded(.up)) }

    /// `y` е базовата линия.
    func text(_ s: String, x: Int, baseline y: Int, _ c: RGB) {
        guard let cairo, !s.isEmpty else { return }
        CairoDrawing.font(cairo, size: Self.fontSize)
        color(c)
        CairoDrawing.showText(cairo, s, x: Double(x), y: Double(y))
    }

    func centeredText(_ s: String, in r: Rect, _ c: RGB) {
        text(s, x: r.x + max(0, (r.width - textWidth(s)) / 2), baseline: r.y + r.height / 2 + 4, c)
    }
}
