import CCairo
import CX11
import MotifControls
import MotifGraphics
import MotifX11

/// The system tray (System Tray Protocol and XEMBED of freedesktop.org):
/// icons of other programs in the front panel. Toolkits fall back to this
/// protocol where there is no StatusNotifier host.
/// The panel lays the tray out in logical pixels; the icons get physical ones.
final class SystemTray {
    static let iconSize = 22
    private static let gap = 3
    private static let top = 3
    private static let height = 39

    /// The icons need another width.
    var changed: () -> Void = {}
    private let display: OpaquePointer
    private let root: Window
    private let selection: Atom
    private let atoms: AtomTable
    private let props: XProperties
    private let blitter: XImageBlitter
    /// Holds the icons, in the panel.
    private(set) var container: Window = 0
    /// In the order they came; false while the program hides its icon.
    private var icons: [(window: Window, isShown: Bool)] = []
    private var x = -1

    private enum Opcode {
        static let requestDock = 0
    }

    static let atomNames = ["_NET_SYSTEM_TRAY_OPCODE", "_NET_SYSTEM_TRAY_ORIENTATION", "MANAGER", "_XEMBED", "_XEMBED_INFO"]

    /// nil when another tray owns the selection.
    init?(panel: Window, screen: Int32, blitter: XImageBlitter, root: Window, atoms: AtomTable, props: XProperties) {
        display = blitter.display
        self.root = root
        self.blitter = blitter
        self.atoms = atoms
        self.props = props
        selection = XInternAtom(display, "_NET_SYSTEM_TRAY_S\(screen)", 0)
        guard XGetSelectionOwner(display, selection) == 0 else { return nil }
        container = XCreateSimpleWindow(display, panel, 0, Int32(DisplayScale.physical(Self.top)), 1,
                                        UInt32(DisplayScale.physical(Self.height)), 0, 0, 0)
        guard container != 0 else { return nil }
        // Redirected: an icon has the size the panel gives it.
        XSelectInput(display, container, XEventMask.substructureNotify | XEventMask.substructureRedirect)
        props.writeCardinal(0, to: container, property: atoms["_NET_SYSTEM_TRAY_ORIENTATION"])
        paintBackground()
        XSetSelectionOwner(display, selection, container, 0)
        guard XGetSelectionOwner(display, selection) == container else {
            XDestroyWindow(display, container)
            return nil
        }
        send(to: root, about: root, type: atoms["MANAGER"], (0, Int(selection), Int(container), 0, 0),
             mask: XEventMask.structureNotify)
    }

    /// The width the panel keeps free.
    var width: Int { icons.count(where: \.isShown) * (Self.iconSize + Self.gap) }

    func place(x: Int) {
        guard x != self.x else { return }
        self.x = x
        XMoveWindow(display, container, Int32(DisplayScale.physical(x)), Int32(DisplayScale.physical(Self.top)))
    }

    func owns(_ window: Window) -> Bool { icons.contains { $0.window == window } }

    /// The bar under the icons. It is the same in every column, so a narrow
    /// tile does; icons take it with ParentRelative.
    private func paintBackground() {
        let tile = RasterSurface()
        guard tile.prepare(width: 8, height: Self.height) else { return }
        tile.draw { context in
            PanelControls.bar(context, PixelRect(x: 0, y: -Self.top, width: 8, height: FrontPanel.height))
        }
        let screen = XDefaultScreen(display)
        let pixmap = XCreatePixmap(display, container, UInt32(DisplayScale.physical(8)), UInt32(DisplayScale.physical(Self.height)),
                                   UInt32(XDefaultDepth(display, screen)))
        blitter.put(tile, to: pixmap)
        XSetWindowBackgroundPixmap(display, container, pixmap)
        XFreePixmap(display, pixmap)
    }

    /// Takes the events of the tray and its icons; false for all others.
    func handle(_ event: inout XEvent) -> Bool {
        switch event.type {
        case XEventKind.clientMessage where event.xclient.window == container:
            if event.xclient.message_type == atoms["_NET_SYSTEM_TRAY_OPCODE"], event.xclient.data.l.1 == Opcode.requestDock {
                dock(Window(bitPattern: event.xclient.data.l.2))
            }
            return true
        case XEventKind.configureRequest where event.xconfigurerequest.parent == container:
            // It wants another size: it gets the notice of the one it has.
            arrange()
            return true
        case XEventKind.mapRequest where event.xmaprequest.parent == container:
            setShown(event.xmaprequest.window, true)
            return true
        case XEventKind.propertyNotify where owns(event.xproperty.window):
            if event.xproperty.atom == atoms["_XEMBED_INFO"] { setShown(event.xproperty.window, wantsMapping(event.xproperty.window)) }
            return true
        case XEventKind.destroyNotify where owns(event.xdestroywindow.window):
            remove(event.xdestroywindow.window)
            return true
        case XEventKind.reparentNotify where owns(event.xreparent.window):
            if event.xreparent.parent != container { remove(event.xreparent.window) }
            return true
        case XEventKind.selectionClear where event.xselectionclear.selection == selection:
            close(releasing: true)
            return true
        case XEventKind.unmapNotify, XEventKind.mapNotify, XEventKind.configureNotify:
            return event.xany.window == container
        default: return false
        }
    }

    /// Gives the icons back to the root window, for the next tray.
    func close(releasing: Bool = true) {
        guard container != 0 else { return }
        if releasing {
            for icon in icons {
                XSelectInput(display, icon.window, 0)
                XUnmapWindow(display, icon.window)
                XReparentWindow(display, icon.window, root, 0, 0)
                XRemoveFromSaveSet(display, icon.window)
            }
        }
        icons = []
        XDestroyWindow(display, container)
        container = 0
        changed()
    }

    private func dock(_ window: Window) {
        var attributes = XWindowAttributes()
        guard window != 0, window != container, !owns(window),
              XGetWindowAttributes(display, window, &attributes) != 0 else { return }
        XSelectInput(display, window, XEventMask.structureNotify | XEventMask.propertyChange)
        XAddToSaveSet(display, window)
        XUnmapWindow(display, window)
        XReparentWindow(display, window, container, 0, 0)
        // EMBEDDED_NOTIFY, protocol version 0
        send(to: window, about: window, type: atoms["_XEMBED"], (0, 0, 0, Int(container), 0), mask: 0)
        icons.append((window, false))
        setShown(window, wantsMapping(window))
    }

    /// XEMBED_MAPPED of _XEMBED_INFO; without the property it is shown.
    private func wantsMapping(_ window: Window) -> Bool {
        let info = props.readLongs(from: window, property: atoms["_XEMBED_INFO"], type: atoms["_XEMBED_INFO"], limit: 2)
        return info.count < 2 || info[1] & 1 != 0
    }

    private func setShown(_ window: Window, _ isShown: Bool) {
        guard let index = icons.firstIndex(where: { $0.window == window }), icons[index].isShown != isShown else { return }
        icons[index].isShown = isShown
        arrange()
        if isShown { XMapRaised(display, window) } else { XUnmapWindow(display, window) }
        changed()
    }

    private func remove(_ window: Window) {
        icons.removeAll { $0.window == window }
        arrange()
        changed()
    }

    private func arrange() {
        let size = UInt32(DisplayScale.physical(Self.iconSize)), y = Int32(DisplayScale.physical((Self.height - Self.iconSize) / 2))
        for (index, icon) in icons.filter(\.isShown).enumerated() {
            XMoveResizeWindow(display, icon.window, Int32(DisplayScale.physical(index * (Self.iconSize + Self.gap))), y, size, size)
        }
        if width > 0 {
            XResizeWindow(display, container, UInt32(DisplayScale.physical(width)), UInt32(DisplayScale.physical(Self.height)))
            XMapWindow(display, container)
        } else {
            XUnmapWindow(display, container)
        }
    }

    private func send(to destination: Window, about window: Window, type: Atom, _ data: (Int, Int, Int, Int, Int), mask: Int) {
        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.window = window
        event.xclient.message_type = type
        event.xclient.format = 32
        event.xclient.data.l = data
        XSendEvent(display, destination, 0, mask, &event)
    }
}
