import CX11
import DtPanelCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11

/// What the file views and the desktop share: the X connection, the event
/// loop, icons, the open menu, the clipboard and drag and drop.
/// Everything here belongs to the main (X) thread; workers report back
/// through `mailbox`.
final class AppContext {
    let display: OpaquePointer
    let screen: Int32
    let root: Window
    let blitter: XImageBlitter
    let router = XEventRouter()
    let mailbox = MainThreadMailbox()
    private(set) lazy var clipboard = ClipboardService(context: self)
    /// For the text in names and in the location field.
    private(set) lazy var textClipboard = FormClipboard(display: display, root: root, router: router)
    private(set) lazy var drag = DragService(context: self)

    /// Runs before the loop sleeps: views repaint what changed.
    var beforeWait: [() -> Void] = []
    /// Newly decoded icons arrived.
    var iconsChanged: [() -> Void] = []
    var stopped = false

    private let icons: DesktopIconCache
    private var atoms: [String: Atom] = [:]
    private var menu: CascadeMenu?
    private var menuActions: [() -> Void] = []
    private var menuOrigin: (x: Int, y: Int)?
    private var menuClosed: (() -> Void)?
    private let scheduler = TimerScheduler()
    private lazy var loop = X11EventLoop(display: display, scheduler: scheduler, mailbox: mailbox) { [unowned self] event in
        dispatch(&event)
    }
    private var nextTimer = 0

    init?() {
        guard let display = XOpenDisplay(nil) else { return nil }
        self.display = display
        screen = XDefaultScreen(display)
        root = XRootWindow(display, screen)
        guard let visual = XDefaultVisual(display, screen) else { return nil }
        blitter = XImageBlitter(display: display, root: root, visual: visual, depth: XDefaultDepth(display, screen))
        icons = DesktopIconCache(edsIconDirectories: FpLoader().iconDirectories())
        // Drag and drop and the clipboard talk to windows of other programs,
        // which may vanish at any moment; that must not end this one.
        XSetErrorHandler { _, _ in 0 }
        _ = fcntl(XConnectionNumber(display), F_SETFD, FD_CLOEXEC)
    }

    private(set) lazy var screenWidth = DisplayScale.screenWidth(display, screen)
    private(set) lazy var screenHeight = DisplayScale.screenHeight(display, screen)
    func screenResized(width: Int, height: Int) { (screenWidth, screenHeight) = (width, height) }
    var properties: XProperties { XProperties(display: display, utf8String: atom("UTF8_STRING")) }

    func atom(_ name: String) -> Atom {
        if let atom = atoms[name] { return atom }
        let atom = XInternAtom(display, name, 0)
        atoms[name] = atom
        return atom
    }

    func atomName(_ atom: Atom) -> String? {
        guard atom != 0, let name = XGetAtomName(display, atom) else { return nil }
        defer { XFree(name) }
        return String(cString: name)
    }

    /// Title, class and WM_DELETE_WINDOW for a top-level window.
    func describe(_ window: Window, title: String, instance: String, className: String) {
        setTitle(window, title)
        var hint = XClassHint(res_name: strdup(instance), res_class: strdup(className))
        XSetClassHint(display, window, &hint)
        free(hint.res_name)
        free(hint.res_class)
        var delete = atom("WM_DELETE_WINDOW")
        XSetWMProtocols(display, window, &delete, 1)
        properties.writeCardinal(Int(getpid()), to: window, property: atom("_NET_WM_PID"))
    }

    func setTitle(_ window: Window, _ title: String) {
        XStoreName(display, window, title)
        properties.writeUtf8(title, to: window, property: atom("_NET_WM_NAME"))
    }

    func isDeleteRequest(_ event: XEvent) -> Bool {
        event.type == XEventKind.clientMessage && event.xclient.message_type == atom("WM_PROTOCOLS")
            && Atom(event.xclient.data.l.0) == atom("WM_DELETE_WINDOW")
    }

    // MARK: Icons

    /// The icon if it is decoded; otherwise nil, and `iconsChanged` follows.
    func icon(_ key: String, size: Int) -> OpaquePointer? {
        if let surface = icons.surface(for: key, size: size) { return surface }
        let mailbox = mailbox
        icons.preload([key], sizes: [size], deliver: { mailbox.post($0) }, completion: { [weak self] in
            guard let self else { return }
            menu?.refreshIcons()
            iconsChanged.forEach { $0() }
        })
        return nil
    }

    // MARK: Menus

    /// Opens a menu with its corner at root position (`x`, `y`).
    func openMenu(_ items: [MenuItem], x: Int, y: Int, time: Time, closed: (() -> Void)? = nil) {
        closeMenu()
        menuActions = []
        let menu = CascadeMenu(blitter: blitter, root: root, router: router, entries: entries(items),
                               screenWidth: screenWidth, screenHeight: screenHeight)
        menu.iconProvider = { [unowned self] key, size in icon(key, size: size) }
        guard menu.open(x: x, top: y, time: time) else {
            menu.close()
            closed?()
            return
        }
        self.menu = menu
        menuClosed = closed
        menuOrigin = (x, y)
    }

    func closeMenu() {
        menu?.close()
        menu = nil
        let closed = menuClosed
        menuClosed = nil
        closed?()
    }

    private func entries(_ items: [MenuItem]) -> [CascadeMenuEntry] {
        items.map { item in
            if item.isSeparator { return .separator() }
            if let children = item.children {
                return CascadeMenuEntry(label: item.label, iconKey: item.icon, kind: .submenu(entries(children)),
                                        isEnabled: item.isEnabled)
            }
            menuActions.append(item.action)
            return CascadeMenuEntry(label: item.label, iconKey: item.icon, tag: menuActions.count - 1,
                                    isEnabled: item.isEnabled, isChecked: item.isChecked, shortcut: item.shortcut)
        }
    }

    /// While a menu is open it has the pointer and keyboard grabs.
    private func handleMenu(_ event: inout XEvent) -> Bool {
        guard let menu else { return false }
        var outcome = CascadeMenu.Outcome.none
        switch event.type {
        case XEventKind.motionNotify:
            menu.pointerMoved(rootX: Int(event.xmotion.x_root), rootY: Int(event.xmotion.y_root))
        case XEventKind.buttonPress:
            menuOrigin = nil
            outcome = menu.buttonPressed(rootX: Int(event.xbutton.x_root), rootY: Int(event.xbutton.y_root))
        case XEventKind.buttonRelease:
            let x = Int(event.xbutton.x_root), y = Int(event.xbutton.y_root)
            // The release of the very click that opened the menu chooses nothing.
            if let origin = menuOrigin, abs(origin.x - x) < 6, abs(origin.y - y) < 6 { break }
            outcome = menu.buttonReleased(rootX: x, rootY: y)
        case XEventKind.keyPress:
            let keys: [UInt: CascadeMenu.Key] = [
                XKey.up: .up, XKey.down: .down, XKey.left: .left, XKey.right: .right,
                XKey.enter: .activate, XKey.keypadEnter: .activate, XKey.space: .activate, XKey.escape: .escape,
            ]
            if let key = keys[XLookupKeysym(&event.xkey, 0)] { outcome = menu.key(key) }
        case XEventKind.keyRelease:
            break
        default:
            return false
        }
        switch outcome {
        case .none: break
        case .close: closeMenu()
        case .activate(let entry):
            let action = menuActions.indices.contains(entry.tag) ? menuActions[entry.tag] : {}
            closeMenu()
            action()
        }
        return true
    }

    // MARK: Event loop

    func watch(_ descriptor: Int32, _ handler: @escaping () -> Void) {
        loop.add(X11EventLoop.Source(fileDescriptor: descriptor) {
            handler()
            return true
        })
    }

    func unwatch(_ descriptor: Int32) { loop.remove(fileDescriptor: descriptor) }

    @discardableResult
    func after(_ seconds: Double, _ action: @escaping () -> Void) -> Int {
        nextTimer += 1
        scheduler.schedule(Self.timerKey(nextTimer), after: seconds, action)
        return nextTimer
    }

    func cancelTimer(_ id: Int?) {
        if let id { scheduler.cancel(Self.timerKey(id)) }
    }

    private static func timerKey(_ id: Int) -> String { "timer-\(id)" }

    func run() {
        loop.run(while: { !stopped }, onBatchEnd: { beforeWait.forEach { $0() } })
        XSync(display, 0)
    }

    private func dispatch(_ event: inout XEvent) {
        if event.type == 34 { // MappingNotify: the keyboard layout changed
            XRefreshKeyboardMapping(&event.xmapping)
            return
        }
        // The router converts by itself.
        var logical = event
        DisplayScale.toLogical(&logical)
        if handleMenu(&logical) || drag.handle(&logical) || clipboard.handle(&event) { return }
        _ = router.route(&event)
    }
}
