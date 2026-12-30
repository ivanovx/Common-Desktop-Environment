import CCairo
import CX11
import Foundation
import MotifGraphics
import MotifX11

/// A window over the whole screen with a wallpaper and a dialog in the
/// middle: the login screen, and the lock of a session.
public final class ScreenWindow {
    enum Failure: Error { case grab }

    /// What is below the window.
    public enum Place {
        /// Nothing yet: the wallpaper goes on the root window too.
        case bareServer
        /// A running session, which stays as it is. The window keeps above
        /// everything but the screen saver.
        case session
    }

    /// The cursor blinks for so long after the last key or click; then
    /// nothing wakes the program any more.
    private static let blinkingSeconds = 15.0

    public let display: OpaquePointer
    public let scheduler = TimerScheduler()
    public let mailbox = MainThreadMailbox()
    /// XKB and other events that the window itself has no use for.
    public var otherEvent: (inout XEvent) -> Void = { _ in }

    private let screen: Int32
    private let root: Window
    private let window: Window
    private let place: Place
    private let dialog: ScreenDialog
    private let background: Background
    private let preferredMonitor: Int
    private let blitter: XImageBlitter
    private let raster = RasterSurface()
    private let saver: ScreenSaverExtension?
    /// The part of the wallpaper that the dialog lies on.
    private var backdrop: OpaquePointer?
    private var area = Area.zero
    private var scale = 1.0
    private var size = (width: 0, height: 0)
    private var blinksUntil = 0.0

    public init(display: OpaquePointer, name: String, over place: Place, dialog: ScreenDialog, background: Background,
                preferredMonitor: Int = 0) {
        self.display = display
        self.place = place
        self.dialog = dialog
        self.background = background
        self.preferredMonitor = preferredMonitor
        // The saver may go away at any moment, also while this window is put below it.
        if place == .session { XSetErrorHandler { _, _ in 0 } }
        screen = XDefaultScreen(display)
        root = XRootWindow(display, screen)
        saver = place == .session ? ScreenSaverExtension(display) : nil
        blitter = XImageBlitter(display: display, root: root, visual: XDefaultVisual(display, screen),
                                depth: XDefaultDepth(display, screen), followsScale: false)
        blitter.share(raster)
        var attributes = XSetWindowAttributes()
        attributes.override_redirect = 1
        attributes.event_mask = XEventMask.keyPress | XEventMask.buttonPress | XEventMask.buttonRelease
            | XEventMask.pointerMotion | XEventMask.exposure
        let cursor = XCreateFontCursor(display, UInt32(XC_left_ptr))
        attributes.cursor = cursor
        window = XCreateWindow(display, root, 0, 0, UInt32(XDisplayWidth(display, screen)),
                               UInt32(XDisplayHeight(display, screen)), 0, 0, X11WindowClass.inputOutput, nil,
                               XWindowAttributeMask.overrideRedirect | XWindowAttributeMask.eventMask
                                   | XWindowAttributeMask.cursor, &attributes)
        XStoreName(display, window, name)
        if place == .bareServer { XDefineCursor(display, root, cursor) }
        XSelectInput(display, root, XEventMask.structureNotify | (place == .session ? XEventMask.substructureNotify : 0))
        layOut(width: Int(XDisplayWidth(display, screen)), height: Int(XDisplayHeight(display, screen)))
        // A new window is above all others; the running saver stays above it.
        restack()
        XMapWindow(display, window)
        blink()
    }

    deinit { if let backdrop { cairo_surface_destroy(backdrop) } }

    // MARK: layout

    /// The wallpaper of every monitor, as the background of the window.
    private func layOut(width: Int, height: Int) {
        guard width > 0, height > 0, size != (width, height) else { return }
        size = (width, height)
        let whole = Area(x: 0, y: 0, width: width, height: height)
        let monitors = Monitors.list(display, screen: whole)
        let monitor = monitors.indices.contains(preferredMonitor) ? monitors[preferredMonitor] : monitors[0]
        scale = interfaceScale(height: monitor.height)
        area = dialogArea(dialog, on: monitor, scale: scale)

        if let backdrop { cairo_surface_destroy(backdrop) }
        backdrop = cairo_image_surface_create(CAIRO_FORMAT_RGB24, Int32(area.width), Int32(area.height))
        let picture = RasterSurface()
        guard picture.prepare(width: width, height: height), let surface = picture.surface else { return }
        picture.draw { context in
            cairo_set_source_rgb(context, 0, 0, 0)
            cairo_paint(context)
            for monitor in monitors {
                guard let part = background.surface(width: monitor.width, height: monitor.height) else { continue }
                cairo_set_source_surface(context, part, Double(monitor.x), Double(monitor.y))
                cairo_paint(context)
                cairo_surface_destroy(part)
            }
        }
        if let backdrop, let context = cairo_create(backdrop) {
            cairo_set_source_surface(context, surface, -Double(area.x), -Double(area.y))
            cairo_paint(context)
            cairo_destroy(context)
        }
        let pixmap = XCreatePixmap(display, root, UInt32(width), UInt32(height), UInt32(XDefaultDepth(display, screen)))
        blitter.put(picture, to: pixmap)
        XResizeWindow(display, window, UInt32(width), UInt32(height))
        for target in place == .bareServer ? [root, window] : [window] {
            XSetWindowBackgroundPixmap(display, target, pixmap)
            XClearWindow(display, target)
        }
        XFreePixmap(display, pixmap)
        dialog.needsDisplay = true
    }

    private func restack() {
        guard place == .session else { return }
        if let shown = saver?.shownWindow {
            var changes = XWindowChanges()
            changes.sibling = shown
            changes.stack_mode = Below
            XConfigureWindow(display, window, UInt32(CWSibling | CWStackMode), &changes)
        } else {
            XRaiseWindow(display, window)
        }
    }

    // MARK: input

    /// The keyboard (and the server) for the login screen alone. When that
    /// is refused, nobody should type a password.
    public func grab(server: Bool, seconds: Int) throws {
        let deadline = Date().addingTimeInterval(Double(max(seconds, 1)))
        XSync(display, 0)
        while !grabKeyboard() {
            guard Date() < deadline else { throw Failure.grab }
            usleep(50_000)
        }
        XSetInputFocus(display, window, Int32(RevertToPointerRoot), 0)
        if server { XGrabServer(display) }
        XSync(display, 0)
    }

    private func grabKeyboard() -> Bool { XGrabKeyboard(display, window, 1, GrabModeAsync, GrabModeAsync, 0) == GrabSuccess }

    /// Takes the keyboard and the pointer, as soon as they are free: an open
    /// menu of another program may still have them.
    public func holdInput() {
        let mask = UInt32(XEventMask.buttonPress | XEventMask.buttonRelease | XEventMask.pointerMotion)
        let hasPointer = XGrabPointer(display, window, 0, mask, GrabModeAsync, GrabModeAsync, 0, 0, 0) == GrabSuccess
        if !grabKeyboard() || !hasPointer { scheduler.schedule("grab", after: 0.1) { [unowned self] in holdInput() } }
    }

    private func blink() {
        blinksUntil = ProcessInfo.processInfo.systemUptime + Self.blinkingSeconds
        guard !scheduler.isScheduled("cursor") else { return }
        scheduler.schedule("cursor", after: 0.6, repeating: true) { [unowned self] in
            if ProcessInfo.processInfo.systemUptime > blinksUntil {
                scheduler.cancel("cursor")
                dialog.cursorVisible = true
            } else {
                dialog.cursorVisible.toggle()
            }
        }
    }

    // MARK: running

    public func run(sources: [X11EventLoop.Source] = [], while shouldContinue: () -> Bool) {
        let loop = X11EventLoop(display: display, sources: sources, scheduler: scheduler, mailbox: mailbox) { [unowned self] in
            dispatch(&$0)
        }
        loop.run(while: shouldContinue) { [unowned self] in if dialog.needsDisplay { redraw() } }
    }

    private func redraw() {
        dialog.needsDisplay = false
        guard raster.prepare(width: area.width, height: area.height) else { return }
        let whole = Area(x: 0, y: 0, width: area.width, height: area.height)
        raster.draw { compose(dialog, on: $0, wallpaper: backdrop, area: whole, scale: scale) }
        blitter.put(raster, to: window, x: area.x, y: area.y)
    }

    private func dispatch(_ event: inout XEvent) {
        func point(_ x: Int32, _ y: Int32) -> (Int, Int) {
            (Int(Double(Int(x) - area.x) / scale) - DialogFrame.shadow, Int(Double(Int(y) - area.y) / scale) - DialogFrame.shadow)
        }
        switch event.type {
        case XEventKind.keyPress:
            blink()
            var symbol: KeySym = 0
            var bytes = [CChar](repeating: 0, count: 32)
            XLookupString(&event.xkey, &bytes, 32, &symbol, nil)
            let state = event.xkey.state
            dialog.key(KeyInput(symbol: symbol, shift: state & 1 != 0, control: state & 4 != 0, alt: state & 8 != 0,
                                capsLock: (state & 2 != 0) != (symbol == 0xFFE5)))
            for i in bytes.indices { bytes[i] = 0 }
        case XEventKind.buttonPress, XEventKind.buttonRelease:
            blink()
            let (x, y) = point(event.xbutton.x, event.xbutton.y)
            let isPress = event.type == XEventKind.buttonPress
            switch event.xbutton.button {
            case 1: dialog.pointer(isPress ? .press : .release, x: x, y: y)
            case 4 where isPress: dialog.pointer(.scrollUp, x: x, y: y)
            case 5 where isPress: dialog.pointer(.scrollDown, x: x, y: y)
            default: break
            }
        case XEventKind.motionNotify:
            let (x, y) = point(event.xmotion.x, event.xmotion.y)
            dialog.pointer(.motion, x: x, y: y)
        case XEventKind.expose: dialog.needsDisplay = true
        case XEventKind.configureNotify where event.xconfigure.window == root:
            layOut(width: Int(event.xconfigure.width), height: Int(event.xconfigure.height))
        case XEventKind.configureNotify where event.xconfigure.window != window: othersMoved()
        case XEventKind.mapNotify where event.xmap.window != window: othersMoved()
        // The saver went away, and what it covered may be above this window.
        case XEventKind.unmapNotify where event.xunmap.window != window: othersMoved()
        default: otherEvent(&event)
        }
    }

    /// A message or a menu may have come above the window. Not at once: two
    /// programs that both want to be on top would keep the server busy.
    private func othersMoved() {
        guard place == .session else { return }
        scheduler.scheduleIfIdle("stack", after: 0.05) { [unowned self] in restack() }
    }

    public func close() {
        XUngrabServer(display)
        XUngrabKeyboard(display, 0)
        XUngrabPointer(display, 0)
        XDestroyWindow(display, window)
        XSync(display, 0)
    }

    /// The end of the connection ends the program.
    public static func openDisplay() -> OpaquePointer? {
        guard let display = XOpenDisplay(nil) else { return nil }
        XSetIOErrorExitHandler(display, { _, _ in _exit(1) }, nil)
        return display
    }
}

/// How much larger the dialog is on a monitor of this height.
func interfaceScale(height: Int) -> Double { height >= 2000 ? 2 : height >= 1400 ? 1.5 : 1 }

/// The dialog, with the room for its shadow, over what `area` cuts from the wallpaper.
func compose(_ dialog: ScreenDialog, on context: OpaquePointer, wallpaper: OpaquePointer?, area: Area, scale: Double) {
    cairo_save(context)
    if let wallpaper {
        cairo_set_source_surface(context, wallpaper, -Double(area.x), -Double(area.y))
    } else {
        cairo_set_source_rgb(context, 0, 0, 0)
    }
    cairo_set_operator(context, CAIRO_OPERATOR_SOURCE)
    cairo_paint(context)
    cairo_restore(context)
    cairo_save(context)
    cairo_scale(context, scale, scale)
    cairo_translate(context, Double(DialogFrame.shadow), Double(DialogFrame.shadow))
    dialog.draw(context)
    cairo_restore(context)
}

func dialogArea(_ dialog: ScreenDialog, on monitor: Area, scale: Double) -> Area {
    let margin = 2 * DialogFrame.shadow
    let width = Int((Double(dialog.size.width + margin) * scale).rounded(.up))
    let height = Int((Double(dialog.size.height + margin + 4) * scale).rounded(.up))
    return Area(x: monitor.x + (monitor.width - width) / 2, y: monitor.y + (monitor.height - height) / 2,
                width: width, height: height)
}

/// Writes the screen `width` x `height` to a PNG, without an X server.
public func render(_ dialog: ScreenDialog, background: Background, width: Int, height: Int, to path: String) -> Bool {
    guard let wallpaper = background.surface(width: width, height: height),
          let screen = cairo_image_surface_create(CAIRO_FORMAT_RGB24, Int32(width), Int32(height)),
          let context = cairo_create(screen) else { return false }
    defer { cairo_destroy(context); cairo_surface_destroy(screen); cairo_surface_destroy(wallpaper) }
    cairo_set_source_surface(context, wallpaper, 0, 0)
    cairo_paint(context)
    let scale = interfaceScale(height: height)
    let place = dialogArea(dialog, on: Area(x: 0, y: 0, width: width, height: height), scale: scale)
    let raster = RasterSurface()
    guard raster.prepare(width: place.width, height: place.height), let surface = raster.surface else { return false }
    raster.draw { compose(dialog, on: $0, wallpaper: wallpaper, area: place, scale: scale) }
    cairo_set_source_surface(context, surface, Double(place.x), Double(place.y))
    cairo_rectangle(context, Double(place.x), Double(place.y), Double(place.width), Double(place.height))
    cairo_fill(context)
    cairo_surface_flush(screen)
    return cairo_surface_write_to_png(screen, path) == CAIRO_STATUS_SUCCESS
}
