import CX11
import MotifGraphics
import MotifX11

/// What the form windows of one program share.
public final class FormContext {
    public let display: OpaquePointer
    public let screen: Int32
    public let root: Window
    public let blitter: XImageBlitter
    public let router: XEventRouter
    /// WM_CLASS: "dtstyle", "Dtstyle".
    public let instance: String, className: String
    let atoms: AtomTable
    /// The open menu, of any window.
    public private(set) lazy var menus = FormMenuHost(self)
    public private(set) lazy var clipboard = FormClipboard(display: display, root: root, router: router)

    public init(blitter: XImageBlitter, router: XEventRouter, instance: String, className: String) {
        self.blitter = blitter
        self.router = router
        self.instance = instance
        self.className = className
        display = blitter.display
        screen = XDefaultScreen(display)
        root = XRootWindow(display, screen)
        atoms = AtomTable(display: display, names: [
            "WM_PROTOCOLS", "WM_DELETE_WINDOW", "UTF8_STRING", "_NET_WM_NAME", "_NET_WM_WINDOW_TYPE",
            "_NET_WM_WINDOW_TYPE_DIALOG", "WM_SAVE_YOURSELF", "_NET_WM_WINDOW_TYPE_NORMAL", "_NET_WM_PID",
        ])
    }

    public var screenWidth: Int { DisplayScale.screenWidth(display, screen) }
    public var screenHeight: Int { DisplayScale.screenHeight(display, screen) }
}
