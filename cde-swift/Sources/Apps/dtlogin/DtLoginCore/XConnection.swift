// Граница към Xlib/XCB за reset.c, server.c и fontpath.c.
// Реалната реализация (над libX11 или libxcb) идва с C interop; логиката на
// dtlogin се тества върху фалшиви реализации на тези протоколи.

/// Отворена връзка към X сървър (в C: Display*).
public protocol XConnection: AnyObject {
    /// ConnectionNumber(): дескриптор на сокета
    var connectionNumber: Int32 { get }
    /// ScreenCount()
    var screenCount: Int { get }
    /// RootWindow(screen)
    func rootWindow(screen: Int) -> UInt
    /// XQueryTree: децата на прозореца, nil при неуспех
    func queryTree(window: UInt) -> [UInt]?
    /// XKillClient
    func killClient(_ resource: UInt)
    /// XSync
    func sync(discard: Bool)
    /// XNoOp + XSync + изчистване на чакащите събития.
    /// false, ако връзката е прекъсната (в C: IO error handler -> PingLost).
    func noOpSync() -> Bool
    /// XSetErrorHandler(ignoreErrors) / XSetErrorHandler(NULL)
    func setIgnoreErrors(_ ignore: Bool)
    /// XCloseDisplay
    func close()
}

/// XOpenDisplay
public protocol XConnector {
    func open(displayName: String) -> XConnection?
}
