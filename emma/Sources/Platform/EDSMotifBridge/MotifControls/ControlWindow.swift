import CCairo
import EDSGeometry
import CX11
import MotifGraphics
import MotifX11

/// An X window (override-redirect unless asked otherwise) whose pixels are retained client-side.
///
/// - `paint` draws the whole window; `invalidate(_:)` + `commit()` repaint
///   only the damaged rectangles and upload only those (a menu hover
///   touches two rows instead of the whole menu).
/// - Expose re-uploads cached pixels: no Cairo work, no layout, no text
///   shaping. The previous dialogs rebuilt their full image (and a new
///   blitter and GC) on every Expose.
/// - Registered with an XEventRouter, the window repairs its own Expose
///   events; owners keep handling input themselves.
/// - `setNeedsRepaint(_:)` leaves the repaint to the end of the event
///   batch: ten changed controls cost one repaint and one upload.
///
/// - A window as large as the screen that seldom changes can do without the
///   retained pixels (`retainsPixels: false`): it is painted in strips, and
///   an Expose paints the exposed part again.
///
/// Positions and sizes are logical pixels (see `DisplayScale`).
public final class ControlWindow: XEventTarget, Repaintable {
    public private(set) var window: Window = 0
    public private(set) var width: Int
    public private(set) var height: Int

    /// Full repaint of the window content in window coordinates.
    public var paint: ((OpaquePointer) -> Void)?
    /// Core-X drawing layered over the uploaded image (e.g. client icon
    /// pixmaps that live on the server). Runs after every upload.
    public var overlay: (() -> Void)?
    /// Events other than Expose that come here through the router.
    public var inputHandler: ((inout XEvent) -> Bool)?

    private let blitter: XImageBlitter
    private let raster = RasterSurface()
    private let retainsPixels: Bool
    /// The rows painted at a time without retained pixels.
    private static let stripHeight = 128
    private weak var router: XEventRouter?
    private var damage = DamageRegion()
    private var valid = false
    /// Waits in the RepaintQueue.
    private var isQueued = false

    public init(blitter: XImageBlitter, parent: Window, x: Int = 0, y: Int = 0, width: Int, height: Int,
                eventMask: Int, background: UInt? = nil, name: String? = nil, router: XEventRouter? = nil,
                overrideRedirect: Bool = true, retainsPixels: Bool = true) {
        self.blitter = blitter
        self.width = max(1, width)
        self.height = max(1, height)
        self.router = router
        self.retainsPixels = retainsPixels
        if retainsPixels { blitter.share(raster) }
        let display = blitter.display
        var attributes = XSetWindowAttributes()
        attributes.override_redirect = overrideRedirect ? 1 : 0
        attributes.event_mask = eventMask | XEventMask.exposure
        // Server-side background avoids a flash of garbage before the first
        // upload; the default (None) would show whatever was below.
        var mask = XWindowAttributeMask.overrideRedirect | XWindowAttributeMask.eventMask
        if let background {
            attributes.background_pixel = background
            mask |= XWindowAttributeMask.backPixel
        }
        window = XCreateWindow(
            display, parent, Int32(DisplayScale.physical(x)), Int32(DisplayScale.physical(y)),
            UInt32(DisplayScale.physical(self.width)), UInt32(DisplayScale.physical(self.height)), 0,
            0, X11WindowClass.inputOutput, blitter.visualPointer, mask, &attributes
        )
        guard window != 0 else { return }
        if let name { XStoreName(display, window, name) }
        router?.register(window, self)
    }

    deinit { destroy() }

    public var isAlive: Bool { window != 0 }

    public func move(x: Int, y: Int) {
        guard window != 0 else { return }
        XMoveWindow(blitter.display, window, Int32(DisplayScale.physical(x)), Int32(DisplayScale.physical(y)))
    }

    public func resize(width: Int, height: Int) {
        let width = max(1, width)
        let height = max(1, height)
        guard window != 0, width != self.width || height != self.height else { return }
        self.width = width
        self.height = height
        XResizeWindow(blitter.display, window, UInt32(DisplayScale.physical(width)), UInt32(DisplayScale.physical(height)))
        valid = false
    }

    /// The server (window manager) already resized the window: follow it
    /// without sending a request back.
    public func sizeChanged(width: Int, height: Int) {
        guard width != self.width || height != self.height else { return }
        self.width = max(1, width)
        self.height = max(1, height)
        valid = false
    }

    public func show(raised: Bool = true) {
        guard window != 0 else { return }
        if raised { XMapRaised(blitter.display, window) } else { XMapWindow(blitter.display, window) }
    }

    public func hide() {
        guard window != 0 else { return }
        XUnmapWindow(blitter.display, window)
        releasePixels()
    }

    /// Drops the retained pixels of a hidden window; showing it repaints.
    public func releasePixels() {
        raster.release()
        damage.removeAll()
        valid = false
        isQueued = false
    }

    public func destroy() {
        guard window != 0 else { return }
        router?.unregister(window)
        XDestroyWindow(blitter.display, window)
        window = 0
        valid = false
    }

    /// Mark `rect` (or everything) for repaint at the next commit().
    public func invalidate(_ rect: PixelRect? = nil) {
        if let rect, valid {
            damage.add(rect)
        } else {
            valid = false
        }
    }

    /// Repaint damage and upload it. Cheap when nothing is damaged.
    public func commit() {
        guard window != 0, let paint else { return }
        guard retainsPixels else { return commitStrips(paint) }
        if !valid || raster.width != width || raster.height != height {
            guard raster.prepare(width: width, height: height) else { return }
            raster.draw(paint)
            blitter.put(raster, to: window)
            valid = true
            damage.removeAll()
            overlay?()
            return
        }
        guard !damage.isEmpty else { return }
        // All drawing before all uploads: a raster in shared memory waits for
        // the server only before the first of them.
        for rect in damage.rects { raster.draw(clip: rect, paint) }
        for rect in damage.rects { blitter.put(raster, rect: rect, to: window) }
        damage.removeAll()
        overlay?()
    }

    private func commitStrips(_ paint: @escaping (OpaquePointer) -> Void) {
        guard !valid || !damage.isEmpty else { return }
        let whole = PixelRect(x: 0, y: 0, width: width, height: height)
        for area in valid ? damage.rects.map({ $0.intersection(whole) }) : [whole] where !area.isEmpty {
            for y in stride(from: area.y, to: area.y + area.height, by: Self.stripHeight) {
                let rows = min(Self.stripHeight, area.y + area.height - y)
                guard raster.prepare(width: area.width, height: rows) else { return }
                raster.draw { context in
                    cairo_translate(context, Double(-area.x), Double(-y))
                    paint(context)
                }
                blitter.put(raster, to: window, x: area.x, y: y)
            }
        }
        raster.release()
        valid = true
        damage.removeAll()
        overlay?()
    }

    /// Full synchronous repaint (invalidate everything + commit).
    public func redraw() {
        valid = false
        commit()
    }

    /// Repaint only `rect` now.
    public func redraw(_ rect: PixelRect) {
        invalidate(rect)
        commit()
    }

    /// Repaint `rect` (or everything) once, when the events at hand are
    /// handled; at once while no event loop runs.
    public func setNeedsRepaint(_ rect: PixelRect? = nil) {
        invalidate(rect)
        guard !isQueued else { return }
        isQueued = true
        RepaintQueue.add(self)
    }

    public func repaintNow() {
        // Released, hidden or destroyed since: nothing to show.
        guard isQueued else { return }
        isQueued = false
        commit()
    }

    // MARK: XEventTarget

    public func handle(_ event: inout XEvent) -> Bool {
        guard event.type == XEventKind.expose else { return inputHandler?(&event) ?? false }
        let expose = event.xexpose
        let area = PixelRect(x: Int(expose.x), y: Int(expose.y), width: Int(expose.width), height: Int(expose.height))
        if valid, retainsPixels {
            blitter.put(raster, rect: area, to: window)
            if expose.count == 0 { overlay?() }
        } else if valid {
            damage.add(area)
            if expose.count == 0 { commit() }
        } else if expose.count == 0 {
            commit()
        }
        return true
    }
}
