import CX11
import MotifGraphics
import DtwmCore
import MotifTheme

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
             icon: TitleIcon?, maximized: Bool, roundedCorners: Bool,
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
            body: bodyColor(for: resources),
            icon: icon,
            maximized: maximized,
            roundedCorners: roundedCorners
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

    /// The theme palette, with any color set by the user's Mwm/Dtwm
    /// resources on top. A resource background replaces the whole gloss.
    private func palette(for resources: MwmResources, active: Bool) -> WindowPalette {
        var palette = active ? WindowPalette.active : .inactive
        let background = colors.color(active ? resources.activeAppearanceBackground : resources.appearanceBackground)
        let light = colors.color(active ? resources.activeTopShadowColor : resources.topShadowColor)
        let dark = colors.color(active ? resources.activeBottomShadowColor : resources.bottomShadowColor)
        if let background {
            palette.titleStops = [GradientStop(0, background), GradientStop(1, dark ?? background)]
            palette.border = background
            palette.titleShadow = nil
        }
        if let light {
            palette.lightOuter = light
            palette.lightInner = light
        }
        if let dark {
            palette.darkOuter = dark
            palette.darkInner = dark
        }
        if let text = colors.color(active ? resources.activeAppearanceForeground : resources.appearanceForeground) {
            palette.titleText = text
            palette.titleShadow = nil
        }
        return palette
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
