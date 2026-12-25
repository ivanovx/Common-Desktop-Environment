// Xlib зад протоколите на DtLoginCore (reset.c, server.c, fontpath.c и частта от
// session.c, която рисува по корена).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import CX11
import DtLoginCore

/// XSetErrorHandler е за целия процес.
private func ignoreXError(_ display: OpaquePointer?, _ event: UnsafeMutablePointer<XErrorEvent>?) -> Int32 { 0 }

public final class XlibConnection: XConnection, FontPathServer, DisplayDecorator {
    private let display: OpaquePointer
    /// Вдига се от Xlib, когато връзката се разпадне; без обработчика Xlib
    /// би прекратила процеса, преди сесията да бъде затворена.
    private let lost = UnsafeMutablePointer<Bool>.allocate(capacity: 1)

    fileprivate init(_ display: OpaquePointer) {
        self.display = display
        lost.initialize(to: false)
        XSetIOErrorExitHandler(display, { _, flag in
            flag?.assumingMemoryBound(to: Bool.self).pointee = true
        }, lost)
    }

    public var connectionNumber: Int32 { XConnectionNumber(display) }
    public var screenCount: Int { Int(XScreenCount(display)) }
    public func rootWindow(screen: Int) -> UInt { XRootWindow(display, Int32(screen)) }

    public func queryTree(window: UInt) -> [UInt]? {
        var root: Window = 0, parent: Window = 0, count: UInt32 = 0
        var children: UnsafeMutablePointer<Window>?
        guard !lost.pointee, XQueryTree(display, window, &root, &parent, &children, &count) != 0 else { return nil }
        defer { if let children { XFree(children) } }
        return children.map { Array(UnsafeBufferPointer(start: $0, count: Int(count))) } ?? []
    }

    public func killClient(_ resource: UInt) { XKillClient(display, resource) }
    public func sync(discard: Bool) { XSync(display, discard ? 1 : 0) }

    public func noOpSync() -> Bool {
        guard !lost.pointee else { return false }
        XNoOp(display)
        XSync(display, 1)
        return !lost.pointee
    }

    public func setIgnoreErrors(_ ignore: Bool) {
        if ignore { _ = XSetErrorHandler(ignoreXError) } else { _ = XSetErrorHandler(nil) }
    }

    public func close() { if !lost.pointee { XCloseDisplay(display) } }

    // MARK: FontPathServer

    public func fontPath() -> [String]? {
        var count: Int32 = 0
        guard let list = XGetFontPath(display, &count) else { return nil }
        defer { XFreeFontPath(list) }
        return (0..<Int(count)).compactMap { list[$0].map { String(cString: $0) } }
    }

    public func setFontPath(_ paths: [String]) {
        var pointers = paths.map { strdup($0) }
        defer { pointers.forEach { free($0) } }
        // Директория, която сървърът не приема, не бива да спре входа.
        setIgnoreErrors(true)
        XSetFontPath(display, &pointers, Int32(pointers.count))
        XSync(display, 0)
        setIgnoreErrors(false)
    }

    // MARK: DisplayDecorator

    public func showBusy() {
        for screen in 0..<XScreenCount(display) {
            let root = XRootWindow(display, screen)
            let cursor = XCreateFontCursor(display, UInt32(XC_watch))
            XDefineCursor(display, root, cursor)
            XFreeCursor(display, cursor)
            XSetWindowBackground(display, root, XBlackPixel(display, screen))
            XClearWindow(display, root)
        }
        XSync(display, 0)
    }
}

public struct XlibConnector: XConnector {
    /// Вика се преди всичко друго от Xlib: проверката на сървъра е в друга нишка.
    public init() { XInitThreads() }

    public func open(displayName: String) -> XConnection? {
        XOpenDisplay(displayName).map { XlibConnection($0) }
    }

    /// Ключовете за следващите XOpenDisplay.
    public static func setAuthorization(name: [UInt8], data: [UInt8]) {
        var name = name.map { CChar(bitPattern: $0) }
        var data = data.map { CChar(bitPattern: $0) }
        XSetAuthorization(&name, Int32(name.count), &data, Int32(data.count))
    }
}
