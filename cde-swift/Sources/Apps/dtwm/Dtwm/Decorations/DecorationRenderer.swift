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
    let icon: TitleIcon?
    let maximized: Bool
    /// The top corners are cut by the frame's bounding shape.
    let roundedCorners: Bool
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
        let icon: TitleIcon?
        let maximized: Bool
        let roundedCorners: Bool
    }

    struct Strip {
        let role: Role
        let surface: RasterSurface
        let x: Int
        let y: Int
        let width: Int
        let height: Int
    }

    /// In physical pixels, as the geometry of clients is.
    private let surfaces = Role.allCases.map { _ in RasterSurface(scale: 1) }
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
            nearBottom: min(key.clientHeight, DisplayScale.physical(8)),
            active: key.active, palette: key.palette, body: key.body, metrics: key.metrics,
            hasBorder: key.hasBorder, hasTitle: key.hasTitle,
            title: top ? key.title : nil,
            pressed: top ? key.pressed : nil,
            controls: top ? key.controls : [],
            icon: top ? key.icon : nil,
            maximized: top && key.maximized,
            roundedCorners: top && key.roundedCorners
        )
    }

    /// True when `render` has to run for `key`. It repaints only the strips
    /// that differ, but must also run when none do (a fullscreen frame has
    /// no strips): `renderedKey` has to describe the current frame.
    func needsRender(_ key: DecorationKey) -> Bool { renderedKey != key }

    /// The server lost the frame's pixels: the next upload sends every strip.
    func contentsLost() {
        needsUpload = Array(repeating: true, count: Role.allCases.count)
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
                if DisplayScale.factor != 1 { cairo_scale(context, Double(DisplayScale.factor), Double(DisplayScale.factor)) }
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

    /// Frees the pixels of a frame nobody sees. Showing it again brings an
    /// Expose, which paints it anew.
    func release() {
        for surface in surfaces { surface.release() }
        invalidate()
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
