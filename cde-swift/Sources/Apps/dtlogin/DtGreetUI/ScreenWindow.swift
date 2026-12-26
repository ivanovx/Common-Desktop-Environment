// Прозорец върху целия екран с тапета и диалог в средата.

import CCairo
import CX11
import Foundation
import MotifGraphics
import MotifX11
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Мониторите през libXinerama, ако я има.
enum Monitors {
    private struct Info { var screen: Int32; var x, y, width, height: Int16 }
    private typealias Query = @convention(c) (OpaquePointer, UnsafeMutablePointer<Int32>) -> UnsafeMutableRawPointer?

    static func list(_ display: OpaquePointer, screen: Area) -> [Area] {
        guard let library = dlopen("libXinerama.so.1", RTLD_NOW),
              let symbol = dlsym(library, "XineramaQueryScreens") else { return [screen] }
        var count: Int32 = 0
        guard let raw = unsafeBitCast(symbol, to: Query.self)(display, &count) else { return [screen] }
        defer { XFree(raw) }
        let infos = raw.bindMemory(to: Info.self, capacity: Int(count))
        let areas = (0..<Int(count)).map {
            Area(x: Int(infos[$0].x), y: Int(infos[$0].y), width: Int(infos[$0].width), height: Int(infos[$0].height))
                .intersection(screen)
        }.filter { !$0.isEmpty }
        return areas.isEmpty ? [screen] : areas
    }
}

/// Колко пъти да се увеличи диалогът на монитор с тази височина.
func interfaceScale(height: Int) -> Double { height >= 2000 ? 2 : height >= 1400 ? 1.5 : 1 }

/// Диалогът (с мястото за сянката) върху изрязаното от тапета.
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

final class ScreenWindow {
    enum Failure: Error { case grab }

    let display: OpaquePointer
    private let screen: Int32
    private let root: Window
    private let window: Window
    private let dialog: ScreenDialog
    private let background: Background
    private let preferredMonitor: Int
    private let blitter: XImageBlitter
    private let raster = RasterSurface()
    private var wallpaper: OpaquePointer?
    private var place = Area.zero
    private var scale = 1.0
    private var size = (width: 0, height: 0)

    let scheduler = TimerScheduler()
    private let mailbox = MainThreadMailbox()

    init(display: OpaquePointer, dialog: ScreenDialog, background: Background, preferredMonitor: Int = 0) {
        self.display = display
        self.dialog = dialog
        self.background = background
        self.preferredMonitor = preferredMonitor
        screen = XDefaultScreen(display)
        root = XRootWindow(display, screen)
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
        XStoreName(display, window, "dtgreet")
        XDefineCursor(display, root, cursor)
        XSelectInput(display, root, XEventMask.structureNotify)
        layOut(width: Int(XDisplayWidth(display, screen)), height: Int(XDisplayHeight(display, screen)))
        XMapRaised(display, window)
    }

    deinit { if let wallpaper { cairo_surface_destroy(wallpaper) } }

    /// Тапетът за всеки монитор поотделно, като фон на корена и на прозореца.
    private func layOut(width: Int, height: Int) {
        guard width > 0, height > 0, size != (width, height) else { return }
        size = (width, height)
        let whole = Area(x: 0, y: 0, width: width, height: height)
        let monitors = Monitors.list(display, screen: whole)

        if let wallpaper { cairo_surface_destroy(wallpaper) }
        wallpaper = cairo_image_surface_create(CAIRO_FORMAT_RGB24, Int32(width), Int32(height))
        let picture = RasterSurface()
        picture.prepare(width: width, height: height)
        if let wallpaper, let context = cairo_create(wallpaper) {
            for monitor in monitors {
                guard let part = background.surface(width: monitor.width, height: monitor.height) else { continue }
                cairo_set_source_surface(context, part, Double(monitor.x), Double(monitor.y))
                cairo_paint(context)
                cairo_surface_destroy(part)
            }
            cairo_destroy(context)
            cairo_surface_flush(wallpaper)
            picture.draw { context in
                cairo_set_source_surface(context, wallpaper, 0, 0)
                cairo_paint(context)
            }
        }
        let pixmap = XCreatePixmap(display, root, UInt32(width), UInt32(height), UInt32(XDefaultDepth(display, screen)))
        blitter.put(picture, to: pixmap)
        XResizeWindow(display, window, UInt32(width), UInt32(height))
        for target in [root, window] {
            XSetWindowBackgroundPixmap(display, target, pixmap)
            XClearWindow(display, target)
        }
        XFreePixmap(display, pixmap)

        let monitor = monitors.indices.contains(preferredMonitor) ? monitors[preferredMonitor] : monitors[0]
        scale = interfaceScale(height: monitor.height)
        place = dialogArea(dialog, on: monitor, scale: scale)
        dialog.needsDisplay = true
    }

    /// Клавиатурата (и сървърът) само за екрана за вход. При отказ няма смисъл да
    /// се пише парола.
    func grab(server: Bool, seconds: Int) throws {
        let deadline = Date().addingTimeInterval(Double(max(seconds, 1)))
        XSync(display, 0)
        while XGrabKeyboard(display, window, 1, GrabModeAsync, GrabModeAsync, 0) != GrabSuccess {
            guard Date() < deadline else { throw Failure.grab }
            usleep(50_000)
        }
        XSetInputFocus(display, window, Int32(RevertToPointerRoot), 0)
        if server { XGrabServer(display) }
        XSync(display, 0)
    }

    func run(sources: [X11EventLoop.Source] = [], while shouldContinue: () -> Bool) {
        let loop = X11EventLoop(display: display, sources: sources, scheduler: scheduler, mailbox: mailbox) { [unowned self] in
            dispatch(&$0)
        }
        loop.run(while: shouldContinue) { [unowned self] in if dialog.needsDisplay { redraw() } }
    }

    private func redraw() {
        dialog.needsDisplay = false
        guard raster.prepare(width: place.width, height: place.height) else { return }
        raster.draw { compose(dialog, on: $0, wallpaper: wallpaper, area: place, scale: scale) }
        blitter.put(raster, to: window, x: place.x, y: place.y)
    }

    private func dispatch(_ event: inout XEvent) {
        func point(_ x: Int32, _ y: Int32) -> (Int, Int) {
            (Int(Double(Int(x) - place.x) / scale) - DialogFrame.shadow, Int(Double(Int(y) - place.y) / scale) - DialogFrame.shadow)
        }
        switch event.type {
        case XEventKind.keyPress:
            var symbol: KeySym = 0
            var bytes = [CChar](repeating: 0, count: 32)
            XLookupString(&event.xkey, &bytes, 32, &symbol, nil)
            let state = event.xkey.state
            dialog.key(KeyInput(symbol: symbol, shift: state & 1 != 0, control: state & 4 != 0, alt: state & 8 != 0,
                                capsLock: (state & 2 != 0) != (symbol == 0xFFE5)))
        case XEventKind.buttonPress, XEventKind.buttonRelease:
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
        default: break
        }
    }

    func close() {
        XUngrabServer(display)
        XUngrabKeyboard(display, 0)
        XDestroyWindow(display, window)
        XSync(display, 0)
    }

    /// Отваря дисплея. Край на връзката прекратява процеса с Notify.abort.
    static func openDisplay() -> OpaquePointer? {
        guard let display = XOpenDisplay(nil) else { return nil }
        XSetIOErrorExitHandler(display, { _, _ in _exit(1) }, nil)
        return display
    }
}

/// Записва екрана `width` x `height` в PNG, без X сървър.
func render(_ dialog: ScreenDialog, background: Background, width: Int, height: Int, to path: String) -> Bool {
    guard let screen = background.surface(width: width, height: height), let context = cairo_create(screen) else { return false }
    defer { cairo_destroy(context); cairo_surface_destroy(screen) }
    let scale = interfaceScale(height: height)
    let place = dialogArea(dialog, on: Area(x: 0, y: 0, width: width, height: height), scale: scale)
    let raster = RasterSurface()
    guard raster.prepare(width: place.width, height: place.height), let surface = raster.surface else { return false }
    raster.draw { compose(dialog, on: $0, wallpaper: screen, area: place, scale: scale) }
    cairo_set_source_surface(context, surface, Double(place.x), Double(place.y))
    cairo_rectangle(context, Double(place.x), Double(place.y), Double(place.width), Double(place.height))
    cairo_fill(context)
    cairo_surface_flush(screen)
    return cairo_surface_write_to_png(screen, path) == CAIRO_STATUS_SUCCESS
}
