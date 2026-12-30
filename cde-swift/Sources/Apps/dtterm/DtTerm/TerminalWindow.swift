import DtTermSystem
import MotifX11

/// The X window of the terminal and what it tells the window manager.
struct TerminalWindow {
    let display: OpaquePointer
    let screen: Int32
    let window: Window
    let visual: UnsafeMutablePointer<Visual>
    let colormap: Colormap
    private let deleteAtom: Atom

    init?(display: OpaquePointer, title: String, width: Int, height: Int) {
        self.display = display
        screen = XDefaultScreen(display)
        guard let visual = XDefaultVisual(display, screen) else { return nil }
        self.visual = visual
        colormap = XDefaultColormap(display, screen)
        window = XCreateSimpleWindow(display, XRootWindow(display, screen), 40, 40,
                                     UInt32(DisplayScale.physical(width)), UInt32(DisplayScale.physical(height)), 1,
                                     XWhitePixel(display, screen), XBlackPixel(display, screen))
        deleteAtom = XInternAtom(display, "WM_DELETE_WINDOW", 0)
        var protocols = deleteAtom
        _ = XSetWMProtocols(display, window, &protocols, 1)
        _ = XSelectInput(display, window, Int(ExposureMask | KeyPressMask | StructureNotifyMask | FocusChangeMask |
            ButtonPressMask | ButtonReleaseMask | PointerMotionMask | PropertyChangeMask))
        setTitle(title)
    }

    func setTitle(_ title: String) { title.withCString { _ = XStoreName(display, window, $0) } }

    /// The class and the size in whole characters, then the window appears.
    func show(width: Int, height: Int, cellWidth: Int, cellHeight: Int, menuHeight: Int, sideWidth: Int) {
        var classHint = XClassHint()
        "dtterm".withCString { name in
            "Dtterm".withCString { className in
                classHint.res_name = UnsafeMutablePointer(mutating: name)
                classHint.res_class = UnsafeMutablePointer(mutating: className)
                _ = XSetClassHint(display, window, &classHint)
            }
        }
        setSizeSteps(cellWidth: cellWidth, cellHeight: cellHeight, menuHeight: menuHeight, sideWidth: sideWidth)
        _ = XResizeWindow(display, window, UInt32(DisplayScale.physical(width)), UInt32(DisplayScale.physical(height)))
        _ = XMapWindow(display, window)
    }

    /// The window changes its size by whole characters. `sideWidth` is what
    /// the scrollbar takes.
    func setSizeSteps(cellWidth: Int, cellHeight: Int, menuHeight: Int, sideWidth: Int) {
        func pixels(_ value: Int) -> Int32 { Int32(DisplayScale.physical(value)) }
        var size = XSizeHints()
        size.flags = PMinSize | PResizeInc | PBaseSize
        size.base_width = pixels(sideWidth); size.base_height = pixels(menuHeight)
        size.min_width = pixels(sideWidth + cellWidth * 20); size.min_height = pixels(menuHeight + cellHeight * 5)
        size.width_inc = pixels(cellWidth); size.height_inc = pixels(cellHeight)
        XSetWMNormalHints(display, window, &size)
    }

    /// Asks the window manager for the focus (EWMH), as a click with the
    /// right button does not give it.
    func activate(time: Time) {
        let properties = XProperties(display: display, utf8String: 0)
        properties.sendClientMessage(to: XRootWindow(display, screen), window: window,
                                     type: XInternAtom(display, "_NET_ACTIVE_WINDOW", 0), data: (1, Int(time), 0, 0, 0),
                                     mask: Int(SubstructureRedirectMask | SubstructureNotifyMask))
    }

    func isCloseRequest(_ event: XClientMessageEvent) -> Bool { Atom(event.data.l.0) == deleteAtom }

    /// Inverts the window, for the visual bell.
    func invert(width: Int, height: Int) {
        let gc = XDefaultGC(display, screen)
        _ = XSetFunction(display, gc, GXinvert)
        _ = XFillRectangle(display, window, gc, 0, 0, UInt32(DisplayScale.physical(width)),
                           UInt32(DisplayScale.physical(height)))
        _ = XSetFunction(display, gc, GXcopy)
        _ = XFlush(display)
    }
}
