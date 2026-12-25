import CCairo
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
public final class ControlWindow: XEventTarget {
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
    private weak var router: XEventRouter?
    private var damage = DamageRegion()
    private var valid = false

    public init(blitter: XImageBlitter, parent: Window, x: Int = 0, y: Int = 0, width: Int, height: Int,
                eventMask: Int, background: UInt? = nil, name: String? = nil, router: XEventRouter? = nil,
                overrideRedirect: Bool = true) {
        self.blitter = blitter
        self.width = max(1, width)
        self.height = max(1, height)
        self.router = router
        blitter.share(raster)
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
            display, parent, Int32(x), Int32(y), UInt32(self.width), UInt32(self.height), 0,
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
        XMoveWindow(blitter.display, window, Int32(x), Int32(y))
    }

    public func resize(width: Int, height: Int) {
        let width = max(1, width)
        let height = max(1, height)
        guard window != 0, width != self.width || height != self.height else { return }
        self.width = width
        self.height = height
        XResizeWindow(blitter.display, window, UInt32(width), UInt32(height))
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
        for rect in damage.rects {
            raster.draw(clip: rect, paint)
            blitter.put(raster, rect: rect, to: window)
        }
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

    // MARK: XEventTarget

    public func handle(_ event: inout XEvent) -> Bool {
        guard event.type == XEventKind.expose else { return inputHandler?(&event) ?? false }
        let expose = event.xexpose
        if valid {
            blitter.put(raster, rect: PixelRect(x: Int(expose.x), y: Int(expose.y),
                                                width: Int(expose.width), height: Int(expose.height)),
                        to: window)
            if expose.count == 0 { overlay?() }
        } else if expose.count == 0 {
            commit()
        }
        return true
    }
}
