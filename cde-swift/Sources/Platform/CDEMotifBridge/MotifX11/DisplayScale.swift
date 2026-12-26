import CX11
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// Integer scale of everything a program draws: 1, or 2 on dense screens.
///
/// Widgets, layouts and event handlers work in logical pixels. The factor is
/// applied at three places only: rasters (`RasterSurface` sets it as the
/// device scale of Cairo, so text and lines stay sharp), windows
/// (`ControlWindow`), and events (`XEventRouter` hands out logical ones).
/// The window manager keeps the geometry of clients in physical pixels.
///
/// The factor is one for the whole process. It is set once, before the first
/// window and before any worker thread, by `configure(_:)`.
public enum DisplayScale {
    public static let maximum = 2
    nonisolated(unsafe) public private(set) static var factor = 1

    /// `CDE_SCALE`, else `Xft.dpi` of the display, else the size of the
    /// screen as the server reports it.
    public static func configure(_ display: OpaquePointer) {
        let resources = XResourceManagerString(display).map { String(cString: $0) } ?? ""
        let screen = XDefaultScreen(display)
        factor = factor(environment: getenv("CDE_SCALE").map { String(cString: $0) }, resources: resources,
                        height: Int(XDisplayHeight(display, screen)), millimeters: Int(XDisplayHeightMM(display, screen)))
    }

    /// The decision alone, without a display.
    public static func factor(environment: String?, resources: String, height: Int, millimeters: Int) -> Int {
        if let environment, let wanted = Double(environment), wanted > 0 { return clamped(wanted) }
        if let dpi = fontDPI(in: resources) { return clamped(dpi / 96) }
        // Servers often make the millimeters up from 96 dpi; when they do
        // not, a small dense screen still needs the room.
        guard millimeters > 0, height >= 1800 else { return 1 }
        return clamped(Double(height) * 25.4 / Double(millimeters) / 96)
    }

    /// 1.75 and more is 2: 1.5 would leave too little room on the screen.
    private static func clamped(_ value: Double) -> Int {
        value.isFinite && value >= 1.75 ? maximum : 1
    }

    static func fontDPI(in resources: String) -> Double? {
        for line in resources.utf8.split(separator: UInt8(ascii: "\n")) where line.starts(with: "Xft.dpi".utf8) {
            guard let colon = line.firstIndex(of: UInt8(ascii: ":")) else { continue }
            let value = line[line.index(after: colon)...].filter { $0 != 0x20 && $0 != 0x09 && $0 != 0x0D }
            if let dpi = Double(String(decoding: value, as: UTF8.self)), dpi > 0 { return dpi }
        }
        return nil
    }

    // MARK: coordinates

    /// Rounds down, also left of and above the screen.
    @inline(__always) public static func logical(_ value: Int) -> Int { factor == 1 ? value : value >> 1 }
    @inline(__always) public static func physical(_ value: Int) -> Int { value * factor }

    public static func screenWidth(_ display: OpaquePointer, _ screen: Int32) -> Int { logical(Int(XDisplayWidth(display, screen))) }
    public static func screenHeight(_ display: OpaquePointer, _ screen: Int32) -> Int { logical(Int(XDisplayHeight(display, screen))) }

    /// `XTranslateCoordinates` in logical pixels.
    public static func translate(_ display: OpaquePointer, from source: Window, to target: Window, x: Int, y: Int)
        -> (x: Int, y: Int, child: Window)? {
        var newX: Int32 = 0, newY: Int32 = 0, child: Window = 0
        guard XTranslateCoordinates(display, source, target, Int32(physical(x)), Int32(physical(y)), &newX, &newY, &child) != 0 else {
            return nil
        }
        return (logical(Int(newX)), logical(Int(newY)), child)
    }

    /// Where the pointer is on the screen, in logical pixels.
    public static func pointer(_ display: OpaquePointer, root: Window) -> (x: Int, y: Int) {
        var rootWindow: Window = 0, child: Window = 0, state: UInt32 = 0
        var rootX: Int32 = 0, rootY: Int32 = 0, x: Int32 = 0, y: Int32 = 0
        XQueryPointer(display, root, &rootWindow, &child, &rootX, &rootY, &x, &y, &state)
        return (logical(Int(rootX)), logical(Int(rootY)))
    }

    /// Turns the coordinates and sizes of an event into logical pixels.
    public static func toLogical(_ event: inout XEvent) {
        guard factor != 1 else { return }
        @inline(__always) func scale(_ value: inout Int32) { value >>= 1 }
        switch event.type {
        case XEventKind.keyPress, XEventKind.keyRelease:
            scale(&event.xkey.x); scale(&event.xkey.y)
            scale(&event.xkey.x_root); scale(&event.xkey.y_root)
        case XEventKind.buttonPress, XEventKind.buttonRelease:
            scale(&event.xbutton.x); scale(&event.xbutton.y)
            scale(&event.xbutton.x_root); scale(&event.xbutton.y_root)
        case XEventKind.motionNotify:
            scale(&event.xmotion.x); scale(&event.xmotion.y)
            scale(&event.xmotion.x_root); scale(&event.xmotion.y_root)
        case XEventKind.enterNotify, XEventKind.leaveNotify:
            scale(&event.xcrossing.x); scale(&event.xcrossing.y)
            scale(&event.xcrossing.x_root); scale(&event.xcrossing.y_root)
        case XEventKind.expose:
            // Grows to whole logical pixels.
            let right = event.xexpose.x + event.xexpose.width, bottom = event.xexpose.y + event.xexpose.height
            scale(&event.xexpose.x); scale(&event.xexpose.y)
            event.xexpose.width = (right + 1) >> 1 - event.xexpose.x
            event.xexpose.height = (bottom + 1) >> 1 - event.xexpose.y
        case XEventKind.configureNotify:
            scale(&event.xconfigure.x); scale(&event.xconfigure.y)
            // Rounded up: a window of an odd size has no bare edge.
            event.xconfigure.width = (event.xconfigure.width + 1) >> 1
            event.xconfigure.height = (event.xconfigure.height + 1) >> 1
        default: break
        }
    }
}
