import CX11
import DtFileCore
import DtPanelCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11

/// One row of a pull-down or context menu together with what it does.
struct MenuItem {
    var label: String
    var icon: String?
    var shortcut: String?
    var isEnabled = true
    var isChecked = false
    var children: [MenuItem]?
    var isSeparator = false
    var action: () -> Void = {}

    init(_ label: String, icon: String? = nil, shortcut: String? = nil, enabled: Bool = true,
         checked: Bool = false, action: @escaping () -> Void) {
        self.label = label
        self.icon = icon
        self.shortcut = shortcut
        isEnabled = enabled
        isChecked = checked
        self.action = action
    }

    init(_ label: String, icon: String? = nil, children: [MenuItem]) {
        self.label = label
        self.icon = icon
        self.children = children
        isEnabled = !children.isEmpty
    }

    static var separator: MenuItem {
        var item = MenuItem("", action: {})
        item.isSeparator = true
        return item
    }
}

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
    private(set) lazy var drag = DragService(context: self)

    /// Runs before the loop sleeps: views repaint what changed.
    var beforeWait: [() -> Void] = []
    /// Newly decoded icons arrived.
    var iconsChanged: [() -> Void] = []
    var stopped = false

    private let icons: DesktopIconCache
    private var requestedIcons = Set<String>()
    private var atoms: [String: Atom] = [:]
    private var menu: CascadeMenu?
    private var menuActions: [() -> Void] = []
    private var menuOrigin: (x: Int, y: Int)?
    private var menuClosed: (() -> Void)?
    private var sources: [(descriptor: Int32, handler: () -> Void)] = []
    private var timers: [(id: Int, deadline: Date, action: () -> Void)] = []
    private var nextTimer = 0

    init?() {
        guard let display = XOpenDisplay(nil) else { return nil }
        self.display = display
        screen = XDefaultScreen(display)
        root = XRootWindow(display, screen)
        guard let visual = XDefaultVisual(display, screen) else { return nil }
        blitter = XImageBlitter(display: display, root: root, visual: visual, depth: XDefaultDepth(display, screen))
        icons = DesktopIconCache(cdeIconDirectories: FpLoader().iconDirectories())
        // Drag and drop and the clipboard talk to windows of other programs,
        // which may vanish at any moment; that must not end this one.
        XSetErrorHandler { _, _ in 0 }
        _ = fcntl(XConnectionNumber(display), F_SETFD, FD_CLOEXEC)
    }

    private(set) lazy var screenWidth = Int(XDisplayWidth(display, screen))
    private(set) lazy var screenHeight = Int(XDisplayHeight(display, screen))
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
        if requestedIcons.insert("\(key)@\(size)").inserted {
            let mailbox = mailbox
            icons.preload([key], sizes: [size], deliver: { mailbox.post($0) }, completion: { [weak self] in
                guard let self else { return }
                menu?.refreshIcons()
                iconsChanged.forEach { $0() }
            })
        }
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
                Keys.up: .up, Keys.down: .down, Keys.left: .left, Keys.right: .right,
                Keys.returnKey: .activate, Keys.keypadEnter: .activate, Keys.space: .activate, Keys.escape: .escape,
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
        sources.append((descriptor, handler))
    }

    @discardableResult
    func after(_ seconds: Double, _ action: @escaping () -> Void) -> Int {
        nextTimer += 1
        timers.append((nextTimer, Date().addingTimeInterval(seconds), action))
        return nextTimer
    }

    func cancelTimer(_ id: Int?) { timers.removeAll { $0.id == id } }

    func run() {
        while !stopped {
            while !stopped, XPending(display) > 0 {
                var event = XEvent()
                XNextEvent(display, &event)
                if event.type == XEventKind.motionNotify { skipToLastMotion(&event) }
                dispatch(&event)
            }
            let now = Date()
            let due = timers.filter { $0.deadline <= now }
            timers.removeAll { timer in due.contains { $0.id == timer.id } }
            due.forEach { $0.action() }
            if stopped { break }
            beforeWait.forEach { $0() }
            // XPending also flushes; painting may have read new events in.
            if XPending(display) > 0 { continue }
            wait()
        }
        XSync(display, 0)
    }

    private func wait() {
        var descriptors = [pollfd(fd: XConnectionNumber(display), events: Int16(POLLIN), revents: 0),
                           pollfd(fd: mailbox.fileDescriptor ?? -1, events: Int16(POLLIN), revents: 0)]
        descriptors += sources.map { pollfd(fd: $0.descriptor, events: Int16(POLLIN), revents: 0) }
        let timeout = timers.map(\.deadline).min()
            .map { Int32(max(0, min(60_000, $0.timeIntervalSinceNow * 1000 + 1))) }
        guard poll(&descriptors, nfds_t(descriptors.count), timeout ?? -1) > 0 else { return }
        if descriptors[0].revents & Int16(POLLHUP | POLLERR) != 0 { stopped = true }
        if descriptors[1].revents != 0 { mailbox.drain() }
        for (index, source) in sources.enumerated() where descriptors[index + 2].revents != 0 { source.handler() }
    }

    /// Only the newest of consecutive motion events matters.
    private func skipToLastMotion(_ event: inout XEvent) {
        while XPending(display) > 0 {
            var next = XEvent()
            XPeekEvent(display, &next)
            guard next.type == XEventKind.motionNotify, next.xmotion.window == event.xmotion.window,
                  next.xmotion.state == event.xmotion.state else { return }
            XNextEvent(display, &event)
        }
    }

    private func dispatch(_ event: inout XEvent) {
        if event.type == 34 { // MappingNotify: the keyboard layout changed
            XRefreshKeyboardMapping(&event.xmapping)
            return
        }
        if handleMenu(&event) || drag.handle(&event) || clipboard.handle(&event) { return }
        _ = router.route(&event)
    }
}

enum Keys {
    static let space: UInt = 0x20
    static let backSpace: UInt = 0xFF08
    static let returnKey: UInt = 0xFF0D
    static let escape: UInt = 0xFF1B
    static let home: UInt = 0xFF50
    static let left: UInt = 0xFF51
    static let up: UInt = 0xFF52
    static let right: UInt = 0xFF53
    static let down: UInt = 0xFF54
    static let pageUp: UInt = 0xFF55
    static let pageDown: UInt = 0xFF56
    static let end: UInt = 0xFF57
    static let menu: UInt = 0xFF67
    static let keypadEnter: UInt = 0xFF8D
    static let f2: UInt = 0xFFBF
    static let f5: UInt = 0xFFC2
    static let f10: UInt = 0xFFC7
    static let delete: UInt = 0xFFFF

    static let shiftMask: UInt32 = 1
    static let controlMask: UInt32 = 4
    static let altMask: UInt32 = 8
}

/// A decoded KeyPress.
struct KeyStroke {
    /// The key of the first layout: Ctrl+C stays Ctrl+C on a Cyrillic layout.
    var symbol: UInt
    /// What the key types with the current layout, if anything.
    var text: String?
    var shift: Bool
    var control: Bool
    var alt: Bool
    var time: Time

    init(_ event: inout XEvent) {
        symbol = XLookupKeysym(&event.xkey, 0)
        var typed: KeySym = 0
        var buffer = [CChar](repeating: 0, count: 32)
        _ = XLookupString(&event.xkey, &buffer, 32, &typed, nil)
        let state = event.xkey.state
        shift = state & Keys.shiftMask != 0
        control = state & Keys.controlMask != 0
        alt = state & Keys.altMask != 0
        text = control || alt ? nil : KeyText.text(keysym: typed)
        // Keypad keys act as what they show with the current Num Lock state.
        let navigation: [UInt: UInt] = [0xFF95: Keys.home, 0xFF96: Keys.left, 0xFF97: Keys.up, 0xFF98: Keys.right,
                                        0xFF99: Keys.down, 0xFF9C: Keys.end, 0xFF9F: Keys.delete,
                                        Keys.keypadEnter: Keys.returnKey]
        symbol = navigation[typed] ?? symbol
        time = event.xkey.time
    }
}

extension TextEditor {
    enum Outcome { case editing, commit, cancel }

    /// Applies a key to the field.
    mutating func handle(_ key: KeyStroke) -> Outcome {
        switch key.symbol {
        case Keys.returnKey: return .commit
        case Keys.escape: return .cancel
        case Keys.backSpace: backspace()
        case Keys.delete: deleteForward()
        case Keys.left: left(extending: key.shift)
        case Keys.right: right(extending: key.shift)
        case Keys.home: home(extending: key.shift)
        case Keys.end: end(extending: key.shift)
        case 0x61 where key.control: selectAll()
        default: if let text = key.text { insert(text) }
        }
        return .editing
    }
}
