import CICE

/// libICE's default IO error handler calls exit(): one lost connection would
/// take the whole program down. As in C dtsession (InstallIOErrorHandler in
/// SmXSMP.c), chain only to a previous handler that is not the default one;
/// the broken connection is closed when IceProcessMessages fails.
public enum ICEErrorHandler {
    private static var previous: IceIOErrorHandler?

    private static let installed: Void = {
        previous = IceSetIOErrorHandler(nil)
        let defaultHandler = IceSetIOErrorHandler { ice in ICEErrorHandler.previous?(ice) }
        if let handler = previous, let defaultHandler,
           unsafeBitCast(handler, to: UnsafeRawPointer.self) == unsafeBitCast(defaultHandler, to: UnsafeRawPointer.self) {
            previous = nil
        }
    }()

    /// Works once; more calls change nothing.
    public static func install() { _ = installed }
}
