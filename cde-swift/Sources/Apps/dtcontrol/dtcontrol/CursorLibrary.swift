import CX11
import Foundation

/// The cursor of the desktop, changed while it runs. libXcursor is opened at
/// run time, as libX11 itself does; without it the change comes with the
/// programs that start next.
enum CursorLibrary {
    private typealias SetTheme = @convention(c) (OpaquePointer?, UnsafePointer<CChar>?) -> Int32
    private typealias SetSize = @convention(c) (OpaquePointer?, Int32) -> Int32
    private typealias Load = @convention(c) (OpaquePointer?, UnsafePointer<CChar>?) -> Cursor

    /// Shows the arrow of `theme` on the root window, and so on all windows
    /// without a cursor of their own. `size` in pixels, nil: the usual one.
    static func show(theme: String, size: Int?, on display: OpaquePointer, root: Window) {
        guard let library = (["libXcursor.so.1", "libXcursor.so"] as [String]).lazy.compactMap({ dlopen($0, RTLD_NOW | RTLD_LOCAL) }).first,
              let setTheme = dlsym(library, "XcursorSetTheme"), let setSize = dlsym(library, "XcursorSetDefaultSize"),
              let load = dlsym(library, "XcursorLibraryLoadCursor") else { return }
        _ = unsafeBitCast(setTheme, to: SetTheme.self)(display, theme)
        if let size { _ = unsafeBitCast(setSize, to: SetSize.self)(display, Int32(size)) }
        let cursor = unsafeBitCast(load, to: Load.self)(display, "left_ptr")
        guard cursor != 0 else { return }
        XDefineCursor(display, root, cursor)
        XFreeCursor(display, cursor)
        XFlush(display)
    }
}
