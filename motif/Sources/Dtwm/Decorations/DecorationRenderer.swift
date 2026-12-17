import CCairo
import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
import MotifTheme

/// Everything that determines how one frame looks. Two equal keys produce
/// identical pixels, so a raster is only redrawn when its key changes.
struct DecorationKey: Equatable {
    let frameWidth: Int
    let frameHeight: Int
    let clientX: Int
    let clientY: Int
    let clientWidth: Int
    let clientHeight: Int
    let title: String
    let active: Bool
    let pressed: FrameControl?
    let metrics: FrameMetrics
    let hasBorder: Bool
    let hasTitle: Bool
    let controls: [FrameControl]
    let palette: WindowPalette
    let body: RGBColor
}

/// Rasterized decoration of one frame: the four strips around the client
/// (title bar + top border, left, right, bottom border). The client window
/// covers the rest of the frame, so the WM never stores or paints it.
///
/// Each strip has its own key holding only what affects its pixels, so:
/// - a title change or a pressed button repaints the top strip only;
/// - a vertical resize repaints left/right only (no text shaping);
/// - a horizontal resize repaints top/bottom only.
/// Only strips that were repainted or moved are uploaded.
///
/// Thread confinement: `render` may run on a worker thread; each raster is
/// touched by exactly one thread at a time (the X thread hands it to a
/// worker for the duration of DecorationRenderer.rasterize and waits).
final class DecorationRaster {
    enum Role: Int, CaseIterable {
        case top, left, right, bottom
    }

    /// Pixel-relevant inputs of one strip. Painting is translation-invariant
    /// relative to the edges a strip is attached to, so absolute positions
    /// that do not change its pixels are left out.
    struct StripKey: Equatable {
        let role: Role
        let width: Int
        let height: Int
        let clientX: Int
        let clientY: Int
        let rightGap: Int
        let bottomGap: Int
        /// Small clients bring the bottom edge close to the title; above
        /// this the top strip no longer depends on the frame height.
        let nearBottom: Int
        let active: Bool
        let palette: WindowPalette
        let body: RGBColor
        let metrics: FrameMetrics
        let hasBorder: Bool
        let hasTitle: Bool
        let title: String?
        let pressed: FrameControl?
        let controls: [FrameControl]
    }

    struct Strip {
        let role: Role
        let surface: RasterSurface
        let x: Int
        let y: Int
        let width: Int
        let height: Int
    }

    private let surfaces = Role.allCases.map { _ in RasterSurface() }
    private var stripKeys: [StripKey?] = Array(repeating: nil, count: Role.allCases.count)
    /// Strip origin last uploaded to the frame, per role.
    private var uploadedOrigin: [(x: Int, y: Int)?] = Array(repeating: nil, count: Role.allCases.count)
    private var needsUpload: [Bool] = Array(repeating: true, count: Role.allCases.count)
    private(set) var renderedKey: DecorationKey?

    func strips(for key: DecorationKey) -> [Strip] {
        let middleHeight = key.clientHeight
        let rightWidth = key.frameWidth - key.clientX - key.clientWidth
        let bottomHeight = key.frameHeight - key.clientY - key.clientHeight
        return [
            Strip(role: .top, surface: surfaces[0], x: 0, y: 0, width: key.frameWidth, height: key.clientY),
            Strip(role: .left, surface: surfaces[1], x: 0, y: key.clientY, width: key.clientX, height: middleHeight),
            Strip(role: .right, surface: surfaces[2], x: key.clientX + key.clientWidth, y: key.clientY,
                  width: rightWidth, height: middleHeight),
            Strip(role: .bottom, surface: surfaces[3], x: 0, y: key.clientY + key.clientHeight,
                  width: key.frameWidth, height: bottomHeight),
        ].filter { $0.width > 0 && $0.height > 0 }
    }

    private func stripKey(_ strip: Strip, _ key: DecorationKey) -> StripKey {
        let top = strip.role == .top
        return StripKey(
            role: strip.role, width: strip.width, height: strip.height,
            clientX: key.clientX, clientY: key.clientY,
            rightGap: key.frameWidth - key.clientX - key.clientWidth,
            bottomGap: key.frameHeight - key.clientY - key.clientHeight,
            nearBottom: min(key.clientHeight, 8),
            active: key.active, palette: key.palette, body: key.body, metrics: key.metrics,
            hasBorder: key.hasBorder, hasTitle: key.hasTitle,
            title: top ? key.title : nil,
            pressed: top ? key.pressed : nil,
            controls: top ? key.controls : []
        )
    }

    /// True when some strip must be repainted for `key`.
    func needsRender(_ key: DecorationKey) -> Bool {
        guard renderedKey != key else { return false }
        return strips(for: key).contains { stripKeys[$0.role.rawValue] != stripKey($0, key) }
    }

    func render(_ key: DecorationKey) {
        for strip in strips(for: key) {
            let index = strip.role.rawValue
            let wanted = stripKey(strip, key)
            guard stripKeys[index] != wanted || strip.surface.width != strip.width
                    || strip.surface.height != strip.height else { continue }
            guard strip.surface.prepare(width: strip.width, height: strip.height) else { continue }
            strip.surface.draw { context in
                cairo_translate(context, -Double(strip.x), -Double(strip.y))
                DecorationPainter.paint(context, key: key, includeTitle: strip.role == .top)
            }
            stripKeys[index] = wanted
            needsUpload[index] = true
        }
        renderedKey = key
    }

    /// Strips to send to the server: repainted or moved ones, or all.
    func stripsToUpload(all: Bool) -> [Strip] {
        guard let key = renderedKey else { return [] }
        return strips(for: key).filter { strip in
            let index = strip.role.rawValue
            let origin = uploadedOrigin[index]
            return all || needsUpload[index] || origin == nil || origin! != (strip.x, strip.y)
        }
    }

    func markUploaded(_ strip: Strip) {
        needsUpload[strip.role.rawValue] = false
        uploadedOrigin[strip.role.rawValue] = (strip.x, strip.y)
    }

    func invalidate() {
        renderedKey = nil
        stripKeys = Array(repeating: nil, count: Role.allCases.count)
        uploadedOrigin = Array(repeating: nil, count: Role.allCases.count)
        needsUpload = Array(repeating: true, count: Role.allCases.count)
    }
}
/// Owns rasterization fan-out and the upload of finished strips.
final class DecorationRenderer {
    private enum FillStyle {
        static let solid: Int32 = 0
        static let tiled: Int32 = 1
        static let opaqueStippled: Int32 = 3
    }

    private let display: OpaquePointer
    private let screen: Int32
    private let depth: UInt32
    private let blitter: XImageBlitter
    private let colors: ColorResolver
    private let defaultPalette = WindowPalette()
    private var tileGC: GC?

    init(display: OpaquePointer, screen: Int32, blitter: XImageBlitter, colors: ColorResolver) {
        self.display = display
        self.screen = screen
        self.blitter = blitter
        self.colors = colors
        depth = UInt32(XDefaultDepth(display, screen))
        tileGC = XCreateGC(display, XRootWindow(display, screen), 0, nil)
    }

    func close() {
        if let tileGC { XFreeGC(display, tileGC) }
        tileGC = nil
    }

    /// Resolve resources into a key. X thread (uses the color cache).
    func key(layout: FrameLayout, title: String, active: Bool, pressed: FrameControl?,
             policy: MotifWindowPolicy, resources: MwmResources) -> DecorationKey {
        DecorationKey(
            frameWidth: layout.frameWidth,
            frameHeight: layout.frameHeight,
            clientX: layout.clientX,
            clientY: layout.clientY,
            clientWidth: layout.clientWidth,
            clientHeight: layout.clientHeight,
            title: title,
            active: active,
            pressed: pressed,
            metrics: policy.metrics,
            hasBorder: policy.hasBorder,
            hasTitle: policy.hasTitle,
            controls: FrameControl.allCases.filter { policy.shows($0) },
            palette: palette(for: resources, active: active),
            body: bodyColor(for: resources)
        )
    }

    func bodyColor(for resources: MwmResources) -> RGBColor {
        colors.color(resources.matteBackground ?? resources.appearanceBackground,
                     fallback: RGBColor(hex: 0xD5D6D8))
    }

    /// Rasterize every job, in parallel when there is more than one. Jobs
    /// own distinct rasters, Cairo image surfaces are independent, and the
    /// shared font faces are thread-safe, so workers need no locking.
    /// Small batches (one focus change) run inline: waking worker threads
    /// costs more than painting two title bars.
    func rasterize(_ jobs: [(raster: DecorationRaster, key: DecorationKey)]) {
        let pixels = jobs.reduce(0) { $0 + $1.key.frameWidth * $1.key.clientY }
        ParallelRaster.perform(jobs.count, pixels: pixels) { index in
            jobs[index].raster.render(jobs[index].key)
        }
    }

    /// Upload a rendered raster to its frame window. X thread.
    /// `all` re-sends every strip (Expose); otherwise only repainted or
    /// moved strips go over the wire.
    func present(_ raster: DecorationRaster, frame: Window, resources: MwmResources,
                 bitmapCache: IconBitmapCache?, all: Bool = false) {
        guard let key = raster.renderedKey else { return }
        for strip in raster.stripsToUpload(all: all) where strip.surface.width == strip.width
            && strip.surface.height == strip.height {
            blitter.put(strip.surface, width: strip.width, height: strip.height,
                        to: frame, x: strip.x, y: strip.y)
            raster.markUploaded(strip)
        }
        applyShadowTiles(key: key, frame: frame, resources: resources, bitmapCache: bitmapCache)
    }

    /// Frame background shown by the server wherever the client does not
    /// (yet) cover the body: the body color, or a tiled background pixmap.
    func configureBackground(of frame: Window, resources: MwmResources, active: Bool,
                             bitmapCache: IconBitmapCache?, colormap: Colormap) {
        let name = active ? (resources.activeBackgroundPixmap ?? resources.backgroundPixmap)
            : resources.backgroundPixmap
        if let tile = bitmapCache?.bitmap(named: name), tile.depth == depth {
            XSetWindowBackgroundPixmap(display, frame, tile.pixmap)
            return
        }
        let body = bodyColor(for: resources)
        XSetWindowBackground(display, frame,
                             blitter.pixel(red: body.red, green: body.green, blue: body.blue, colormap: colormap))
    }

    private func palette(for resources: MwmResources, active: Bool) -> WindowPalette {
        let base = defaultPalette
        return WindowPalette(
            activeTop: colors.color(resources.activeAppearanceBackground, fallback: base.activeTop),
            activeBottom: colors.color(
                resources.activeBottomShadowColor ?? resources.activeAppearanceBackground,
                fallback: base.activeBottom
            ),
            inactiveTop: colors.color(resources.appearanceBackground, fallback: base.inactiveTop),
            inactiveBottom: colors.color(
                resources.bottomShadowColor ?? resources.appearanceBackground,
                fallback: base.inactiveBottom
            ),
            border: base.border,
            highlight: colors.color(
                active ? resources.activeTopShadowColor : resources.topShadowColor,
                fallback: base.highlight
            ),
            shadow: colors.color(
                active ? resources.activeBottomShadowColor : resources.bottomShadowColor,
                fallback: base.shadow
            ),
            titleText: colors.color(
                active ? resources.activeAppearanceForeground : resources.appearanceForeground,
                fallback: active ? base.titleText : RGBColor(hex: 0x30343A)
            )
        )
    }

    /// Motif topShadowPixmap/bottomShadowPixmap resources tile the frame
    /// edges server-side, after the strips are in place.
    private func applyShadowTiles(key: DecorationKey, frame: Window, resources: MwmResources,
                                  bitmapCache: IconBitmapCache?) {
        guard key.hasBorder, let bitmapCache,
              resources.topShadowPixmap != nil || resources.bottomShadowPixmap != nil else { return }
        let width = key.frameWidth
        let height = key.frameHeight
        let shadow = max(1, key.metrics.border)
        if let top = bitmapCache.bitmap(named: resources.topShadowPixmap) {
            tile(top, into: frame, x: 0, y: 0, width: width, height: shadow)
            tile(top, into: frame, x: 0, y: shadow, width: shadow, height: max(0, height - shadow * 2))
        }
        if let bottom = bitmapCache.bitmap(named: resources.bottomShadowPixmap) {
            tile(bottom, into: frame, x: 0, y: max(0, height - shadow), width: width, height: shadow)
            tile(bottom, into: frame, x: max(0, width - shadow), y: shadow,
                 width: shadow, height: max(0, height - shadow * 2))
        }
    }

    private func tile(
        _ source: (pixmap: Pixmap, mask: Pixmap, width: UInt32, height: UInt32, depth: UInt32),
        into destination: Drawable, x: Int, y: Int, width: Int, height: Int
    ) {
        guard width > 0, height > 0, source.width > 0, source.height > 0,
              source.depth == 1 || source.depth == depth, let gc = tileGC else { return }
        // The X server repeats the tile; one request per rectangle.
        if source.depth == 1 {
            XSetForeground(display, gc, XBlackPixel(display, screen))
            XSetBackground(display, gc, XWhitePixel(display, screen))
            XSetStipple(display, gc, source.pixmap)
            XSetFillStyle(display, gc, FillStyle.opaqueStippled)
        } else {
            XSetTile(display, gc, source.pixmap)
            XSetFillStyle(display, gc, FillStyle.tiled)
        }
        XSetTSOrigin(display, gc, Int32(x), Int32(y))
        XFillRectangle(display, destination, gc, Int32(x), Int32(y), UInt32(width), UInt32(height))
        XSetFillStyle(display, gc, FillStyle.solid)
        XSetTSOrigin(display, gc, 0, 0)
    }
}

/// Pure Cairo drawing of the JDS-style frame. No X calls; safe on workers.
enum DecorationPainter {
    static func paint(_ context: OpaquePointer, key: DecorationKey, includeTitle: Bool) {
        let palette = key.palette
        let metrics = key.metrics
        let w = Double(key.frameWidth)
        let h = Double(key.frameHeight)
        let border = Double(metrics.border)
        let titleHeight = Double(metrics.titleHeight)

        cairo_set_operator(context, CAIRO_OPERATOR_SOURCE)
        setSource(context, key.hasBorder ? palette.border : key.body)
        cairo_paint(context)

        cairo_set_operator(context, CAIRO_OPERATOR_OVER)
        if key.hasBorder {
            setSource(context, palette.highlight)
            cairo_set_line_width(context, 1)
            cairo_move_to(context, 2, h - 3)
            cairo_line_to(context, 2, 5)
            cairo_curve_to(context, 2, 3, 3, 2, 5, 2)
            cairo_line_to(context, w - 5, 2)
            cairo_stroke(context)
        }

        setSource(context, key.body)
        cairo_rectangle(context, border, border + titleHeight, w - border * 2, h - titleHeight - border * 2)
        cairo_fill(context)

        if key.hasTitle && includeTitle {
            let top = key.active ? palette.activeTop : palette.inactiveTop
            let bottom = key.active ? palette.activeBottom : palette.inactiveBottom
            if let gradient = cairo_pattern_create_linear(0, border, 0, border + titleHeight) {
                cairo_pattern_add_color_stop_rgb(gradient, 0, top.red, top.green, top.blue)
                cairo_pattern_add_color_stop_rgb(gradient, 1, bottom.red, bottom.green, bottom.blue)
                roundedTopRectangle(context, x: border, y: border, width: w - border * 2,
                                    height: titleHeight, radius: 2)
                cairo_set_source(context, gradient)
                cairo_fill(context)
                cairo_pattern_destroy(gradient)
            }

            setSource(context, palette.highlight)
            cairo_set_line_width(context, 1)
            cairo_move_to(context, border + 3, border + 1)
            cairo_line_to(context, w - border - 3, border + 1)
            cairo_stroke(context)

            let layout = FrameLayout(clientWidth: key.frameWidth - metrics.border * 2, clientHeight: 1,
                                     metrics: metrics)
            drawTitle(context, key.title, layout: layout, metrics: metrics, palette: palette)
            for control in key.controls {
                drawControl(context, control, layout: layout, metrics: metrics, pressed: control == key.pressed)
            }
        }

        if key.hasBorder {
            setSource(context, palette.shadow)
            cairo_set_line_width(context, 1)
            cairo_move_to(context, border, h - 2)
            cairo_line_to(context, w - border, h - 2)
            cairo_line_to(context, w - 2, h - border)
            cairo_stroke(context)
        }
    }

    private static func drawTitle(_ context: OpaquePointer, _ title: String, layout: FrameLayout,
                                  metrics: FrameMetrics, palette: WindowPalette) {
        let titleHeight = Double(metrics.titleHeight)
        CairoFonts.select(context, "Sans", bold: true)
        cairo_set_font_size(context, 12)
        var extents = cairo_text_extents_t()
        title.withCString { cairo_text_extents(context, $0, &extents) }

        let controlsLeft = Double(layout.controlRect(.minimize).x - 6)
        let border = Double(metrics.border)
        let clipLeft = border + 4
        let titleX = border + 24
        let baseline = border + (titleHeight - extents.height) / 2 - extents.y_bearing
        cairo_save(context)
        cairo_rectangle(context, clipLeft, border, max(0, controlsLeft - clipLeft - 4), titleHeight)
        cairo_clip(context)
        drawApplicationIcon(context, x: border + 6, y: border + (titleHeight - 15) / 2)
        setSource(context, palette.titleText)
        title.withCString {
            cairo_move_to(context, titleX, baseline)
            cairo_show_text(context, $0)
        }
        cairo_restore(context)
    }

    private static func drawApplicationIcon(_ context: OpaquePointer, x: Double, y: Double) {
        if let gradient = cairo_pattern_create_linear(x, y, x, y + 15) {
            cairo_pattern_add_color_stop_rgb(gradient, 0, 0.88, 0.94, 1.0)
            cairo_pattern_add_color_stop_rgb(gradient, 1, 0.24, 0.42, 0.68)
            roundedRectangle(context, x: x, y: y, width: 15, height: 15, radius: 2)
            cairo_set_source(context, gradient)
            cairo_fill_preserve(context)
            cairo_pattern_destroy(gradient)
        }
        setSource(context, RGBColor(hex: 0x294D7B))
        cairo_set_line_width(context, 0.8)
        cairo_stroke(context)
        setSource(context, RGBColor(hex: 0xF5FAFF))
        cairo_rectangle(context, x + 3, y + 3, 9, 6)
        cairo_fill(context)
        cairo_rectangle(context, x + 5, y + 10, 5, 1)
        cairo_fill(context)
        cairo_rectangle(context, x + 4, y + 12, 7, 1)
        cairo_fill(context)
    }

    private static func drawControl(_ context: OpaquePointer, _ control: FrameControl, layout: FrameLayout,
                                    metrics: FrameMetrics, pressed: Bool) {
        let titleHeight = metrics.titleHeight
        let rect = layout.controlRect(control)
        let x = Double(rect.x) + Double(rect.width) / 2
        let y = Double(metrics.border + (titleHeight - rect.height) / 2) + Double(rect.height) / 2
        let buttonWidth = max(11.0, Double(rect.width) - 2)
        let buttonHeight = max(11.0, Double(rect.height) - 2)
        let buttonX = x - buttonWidth / 2
        let buttonY = y - buttonHeight / 2
        let light: RGBColor
        let dark: RGBColor
        let outline: RGBColor
        let symbol: RGBColor
        switch control {
        case .minimize, .maximize:
            light = RGBColor(hex: pressed ? 0x5E84C8 : 0xD8E9FF)
            dark = RGBColor(hex: pressed ? 0x355D9F : 0x78A1DD)
            outline = RGBColor(hex: 0x315A96)
            symbol = RGBColor(hex: 0x153A6D)
        case .close:
            light = RGBColor(hex: pressed ? 0xB73C3C : 0xF5A0A0)
            dark = RGBColor(hex: pressed ? 0x852626 : 0xD95454)
            outline = RGBColor(hex: 0x8B3030)
            symbol = RGBColor(hex: 0x6E1717)
        }
        if let gradient = cairo_pattern_create_linear(buttonX, buttonY, buttonX, buttonY + buttonHeight) {
            cairo_pattern_add_color_stop_rgb(gradient, 0, light.red, light.green, light.blue)
            cairo_pattern_add_color_stop_rgb(gradient, 1, dark.red, dark.green, dark.blue)
            cairo_rectangle(context, buttonX, buttonY, buttonWidth, buttonHeight)
            cairo_set_source(context, gradient)
            cairo_fill_preserve(context)
            cairo_pattern_destroy(gradient)
        }
        setSource(context, outline)
        cairo_set_line_width(context, 0.8)
        cairo_stroke(context)

        setSource(context, RGBColor(hex: pressed ? 0x7894BD : 0xF5FAFF))
        cairo_set_line_width(context, 1)
        cairo_move_to(context, buttonX + 1, buttonY + buttonHeight - 1)
        cairo_line_to(context, buttonX + 1, buttonY + 1)
        cairo_line_to(context, buttonX + buttonWidth - 1, buttonY + 1)
        cairo_stroke(context)

        setSource(context, symbol)
        cairo_set_line_width(context, 1.5)
        switch control {
        case .minimize:
            cairo_move_to(context, x - 3, y + 2)
            cairo_line_to(context, x + 3, y + 2)
            cairo_stroke(context)
        case .maximize:
            cairo_rectangle(context, x - 3, y - 3, 6, 6)
            cairo_stroke(context)
        case .close:
            cairo_move_to(context, x - 2.5, y - 2.5)
            cairo_line_to(context, x + 2.5, y + 2.5)
            cairo_move_to(context, x + 2.5, y - 2.5)
            cairo_line_to(context, x - 2.5, y + 2.5)
            cairo_stroke(context)
        }
    }

    private static func setSource(_ context: OpaquePointer, _ color: RGBColor) {
        cairo_set_source_rgb(context, color.red, color.green, color.blue)
    }

    private static func roundedRectangle(_ context: OpaquePointer, x: Double, y: Double,
                                         width: Double, height: Double, radius: Double) {
        cairo_new_sub_path(context)
        cairo_arc(context, x + width - radius, y + radius, radius, -Double.pi / 2, 0)
        cairo_arc(context, x + width - radius, y + height - radius, radius, 0, Double.pi / 2)
        cairo_arc(context, x + radius, y + height - radius, radius, Double.pi / 2, Double.pi)
        cairo_arc(context, x + radius, y + radius, radius, Double.pi, 3 * Double.pi / 2)
        cairo_close_path(context)
    }

    private static func roundedTopRectangle(_ context: OpaquePointer, x: Double, y: Double,
                                            width: Double, height: Double, radius: Double) {
        cairo_new_sub_path(context)
        cairo_move_to(context, x, y + height)
        cairo_line_to(context, x, y + radius)
        cairo_arc(context, x + radius, y + radius, radius, Double.pi, 3 * Double.pi / 2)
        cairo_arc(context, x + width - radius, y + radius, radius, -Double.pi / 2, 0)
        cairo_line_to(context, x + width, y + height)
        cairo_close_path(context)
    }
}
