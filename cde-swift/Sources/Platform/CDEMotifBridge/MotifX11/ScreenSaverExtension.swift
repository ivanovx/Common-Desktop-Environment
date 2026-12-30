import CX11
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// MIT-SCREEN-SAVER of one screen. The server itself measures how long
/// nobody has used the computer, and players that show a film can stop it.
///
/// libXss is opened when it is needed: a system without it loses only this.
public final class ScreenSaverExtension {
    private struct Info {
        var window: Window = 0
        var state: Int32 = 0, kind: Int32 = 0
        var tilOrSince: UInt = 0, idle: UInt = 0, eventMask: UInt = 0
    }

    private struct Notice {
        var type: Int32
        var serial: UInt
        var sendEvent: Int32
        var display: OpaquePointer?
        var window: Window, root: Window
        var state: Int32, kind: Int32
        var forced: Int32
        var time: Time
    }

    private typealias QueryExtension = @convention(c) (OpaquePointer, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32
    private typealias QueryInfo = @convention(c) (OpaquePointer, Drawable, UnsafeMutableRawPointer) -> Int32
    private typealias SelectInput = @convention(c) (OpaquePointer, Drawable, UInt) -> Void
    private typealias SetAttributes = @convention(c) (
        OpaquePointer, Drawable, Int32, Int32, UInt32, UInt32, UInt32, Int32, UInt32, UnsafeMutablePointer<Visual>?, UInt,
        UnsafeMutablePointer<XSetWindowAttributes>
    ) -> Void

    private let display: OpaquePointer
    private let root: Window
    private let firstEvent: Int32
    private let queryInfo: QueryInfo
    private let selectInput: SelectInput
    private let setAttributes: SetAttributes

    public init?(_ display: OpaquePointer) {
        guard let library = dlopen("libXss.so.1", RTLD_NOW) ?? dlopen("libXss.so", RTLD_NOW) else { return nil }
        func function<T>(_ name: String, _: T.Type) -> T? { dlsym(library, name).map { unsafeBitCast($0, to: T.self) } }
        var event: Int32 = 0, error: Int32 = 0
        guard let query = function("XScreenSaverQueryExtension", QueryExtension.self), query(display, &event, &error) != 0,
              let info = function("XScreenSaverQueryInfo", QueryInfo.self),
              let select = function("XScreenSaverSelectInput", SelectInput.self),
              let attributes = function("XScreenSaverSetAttributes", SetAttributes.self) else { return nil }
        self.display = display
        root = XDefaultRootWindow(display)
        firstEvent = event
        (queryInfo, selectInput, setAttributes) = (info, select, attributes)
    }

    private var info: Info? {
        var info = Info()
        return queryInfo(display, root, &info) != 0 ? info : nil
    }

    /// Seconds since the last key or movement of the mouse.
    public var idleSeconds: Double { info.map { Double($0.idle) / 1000 } ?? 0 }

    /// The window that the server shows while the saver is on.
    public var shownWindow: Window? {
        guard let info, info.state == 1, info.kind == 2, info.window != 0 else { return nil } // On, External
        return info.window
    }

    /// Asks for the events that `change(in:)` understands.
    public func selectChanges() { selectInput(display, root, 1) } // ScreenSaverNotifyMask

    /// Whether the saver came on or went off; nil for other events.
    public func change(in event: inout XEvent) -> Bool? {
        guard event.type == firstEvent else { return nil }
        let state = withUnsafePointer(to: &event) { $0.withMemoryRebound(to: Notice.self, capacity: 1) { $0.pointee.state } }
        return state == 1 || state == 2 // On, Cycle
    }

    /// From now on the saver is a black window without a cursor, for
    /// programs to draw in. The server makes it and takes it away.
    public func useBlackWindow() {
        let screen = XDefaultScreen(display)
        var attributes = XSetWindowAttributes()
        // The 64-bit X.org server misreads all the plain values but the first
        // one, and that must be its own override-redirect: otherwise the
        // window manager puts a frame around the saver. A pixmap and a
        // cursor are not among the plain values.
        let background = XCreatePixmap(display, root, 1, 1, UInt32(XDefaultDepth(display, screen)))
        let context = XCreateGC(display, background, 0, nil)
        XSetForeground(display, context, XBlackPixel(display, screen))
        XFillRectangle(display, background, context, 0, 0, 1, 1)
        XFreeGC(display, context)
        attributes.background_pixmap = background
        var black = XColor(), alsoBlack = XColor()
        let dot = XCreatePixmap(display, root, 1, 1, 1)
        attributes.cursor = XCreatePixmapCursor(display, dot, dot, &black, &alsoBlack, 0, 0)
        setAttributes(display, root, 0, 0, UInt32(XDisplayWidth(display, screen)), UInt32(XDisplayHeight(display, screen)), 0,
                      0, X11WindowClass.inputOutput, nil, // CopyFromParent
                      XWindowAttributeMask.backPixmap | XWindowAttributeMask.cursor, &attributes)
        XFreePixmap(display, background)
        XFreePixmap(display, dot)
        XFreeCursor(display, attributes.cursor)
    }
}
