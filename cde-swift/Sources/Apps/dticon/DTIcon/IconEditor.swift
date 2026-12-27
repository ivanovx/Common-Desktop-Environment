import CCairo
import CX11
import Foundation
import Glibc
import MotifGraphics
import MotifX11
import SVGRendering

enum Tool: String, CaseIterable {
    case pencil = "Pencil"
    case line = "Line"
    case rectangle = "Rectangle"
    case ellipse = "Ellipse"
    case fill = "Flood fill"
    case erase = "Eraser"
    case picker = "Pick color"
    case select = "Select"
    case paste = "Paste"
    case hotspot = "Hot spot"
    case polyline = "Polyline"
    case polygon = "Polygon"
}

enum PromptAction { case open, save, resize, color }

/// The icon editor: one window with the icon, the tools and the colours.
final class IconEditor {
    let display: OpaquePointer
    let window: Window
    let visual: UnsafeMutablePointer<Visual>
    let screen: Int32
    var surface: OpaquePointer?
    var context: OpaquePointer?
    var width = 960, height = 680
    var doc = IconDocument()
    var undo: [IconDocument] = []
    var currentURL: URL?
    var tool: Tool = .pencil
    var color = RGBA(r: 30, g: 90, b: 190, a: 255)
    var dragStart: (Int, Int)?
    var selection: (Int, Int, Int, Int)?
    var clipboard: IconFragment?
    var pathPoints: [(Int, Int)] = []
    var cursor: (Int, Int)?
    var promptAction: PromptAction = .save
    var filledShapes = false
    var gridEnabled = true
    var prompt: String?
    var promptValue = ""
    var message = "Ready — SVG, XPM/PM, XBM/BM"
    var iconCache = [String: [UInt32]?]()
    var running = true
    var needsPaint = false
    /// What the window shows.
    var scene = PaintedScene<IconLook>()
    var tiles = TileCache()
    let iconsPath: String

    init?() {
        guard let d = XOpenDisplay(nil) else { return nil }
        display = d
        screen = XDefaultScreen(d)
        guard let defaultVisual = XDefaultVisual(d, screen) else {
            XCloseDisplay(d)
            return nil
        }
        visual = defaultVisual
        DisplayScale.configure(d)
        let root = XRootWindow(d, screen)
        let newWindow = XCreateSimpleWindow(
            d, root, 70, 50, UInt32(DisplayScale.physical(960)), UInt32(DisplayScale.physical(680)), 1,
            UInt(XBlackPixel(d, screen)), UInt(XWhitePixel(d, screen)))
        window = newWindow
        let title = "dticon-swift — CDE Icon Editor"
        _ = title.withCString { XStoreName(d, newWindow, $0) }
        XSelectInput(
            d, window,
            ExposureMask | StructureNotifyMask | ButtonPressMask | ButtonReleaseMask | PointerMotionMask | KeyPressMask)
        XMapWindow(d, window)
        let env = ProcessInfo.processInfo.environment
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        let candidates = [
            env["DTICON_ICON_DIR"], env["CDE_CONFIGURATION_TOP"].map { "\($0)/appconfig/icons/C" },
            env["CDE_DATA_TOP"].map { "\($0)/appconfig/icons/C" },
            env["CDE_INSTALLATION_TOP"].map { "\($0)/appconfig/icons/C" }, "/usr/dt/appconfig/icons/C",
            "/usr/local/dt/appconfig/icons/C",
            exe.deletingLastPathComponent().appendingPathComponent("../share/appconfig/icons/C").standardizedFileURL
                .path, FileManager.default.currentDirectoryPath + "/icons",
        ].compactMap { $0 }
        iconsPath = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }) ?? ""
        if !iconsPath.isEmpty { message = "Global SVG icons: \(iconsPath)" }
    }

    private static func scaledContext(_ surface: OpaquePointer) -> OpaquePointer? {
        cairo_surface_set_device_scale(surface, Double(DisplayScale.factor), Double(DisplayScale.factor))
        return cairo_create(surface)
    }

    func run() {
        // Drawing and events are in logical pixels.
        guard
            let xSurface = cairo_xlib_surface_create(
                display, window, visual, Int32(DisplayScale.physical(width)), Int32(DisplayScale.physical(height))),
            let cairoContext = Self.scaledContext(xSurface)
        else {
            XDestroyWindow(display, window)
            XCloseDisplay(display)
            return
        }
        surface = xSurface
        context = cairoContext
        let loop = X11EventLoop(display: display, scheduler: TimerScheduler(), mailbox: MainThreadMailbox()) {
            [unowned self] e in
            DisplayScale.toLogical(&e)
            switch e.type {
            case Expose:
                // There is no back buffer: the exposed pixels are lost.
                scene.invalidate(PixelRect(x: Int(e.xexpose.x), y: Int(e.xexpose.y), width: Int(e.xexpose.width), height: Int(e.xexpose.height)))
                draw()
            case ConfigureNotify:
                width = max(500, Int(e.xconfigure.width))
                height = max(400, Int(e.xconfigure.height))
                cairo_xlib_surface_set_size(
                    xSurface, Int32(DisplayScale.physical(width)), Int32(DisplayScale.physical(height)))
                draw()
            case ButtonPress: handleButton(e.xbutton)
            case MotionNotify:
                if !pathPoints.isEmpty, let point = canvasPoint(Int(e.xmotion.x), Int(e.xmotion.y)) {
                    cursor = point
                    draw()
                }
            case ButtonRelease: finishStroke(e.xbutton)
            case KeyPress: handleKey(e.xkey)
            default: break
            }
        }
        loop.run(
            while: { running },
            onBatchEnd: {
                if needsPaint {
                    needsPaint = false
                    paint()
                }
            })
        cairo_destroy(cairoContext)
        cairo_surface_destroy(xSurface)
        XDestroyWindow(display, window)
        XCloseDisplay(display)
    }

    /// Screen pixels for one of the icon, and where its top left corner is.
    var canvasGeometry: (scale: Int, x: Int, y: Int) {
        let fitting = min((height - 150) / doc.height, (width - 230) / doc.width)
        let scale = max(2, min(12, fitting))
        return (scale, max(15, (width - 180 - doc.width * scale) / 2), max(95, (height - 36 - doc.height * scale) / 2))
    }

    func canvasPoint(_ px: Int, _ py: Int) -> (Int, Int)? {
        let (scale, ox, oy) = canvasGeometry
        let x = (px - ox) / scale
        let y = (py - oy) / scale
        return px >= ox && py >= oy && x < doc.width && y < doc.height ? (x, y) : nil
    }

}
