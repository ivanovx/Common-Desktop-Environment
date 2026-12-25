import CCairo
import CX11
import MotifGraphics
import MotifX11

/// An item of a menu of a form.
public struct FormMenuItem {
    public let label: String
    /// "Ctrl+C". In a menu bar the form runs the item for that key.
    public let shortcut: String?
    public let isEnabled: Bool
    public let isChecked: Bool
    public let children: [FormMenuItem]
    public let isSeparator: Bool
    public let action: () -> Void

    public init(_ label: String, shortcut: String? = nil, isEnabled: Bool = true, isChecked: Bool = false, action: @escaping () -> Void) {
        (self.label, self.shortcut, self.isEnabled, self.isChecked, self.action) = (label, shortcut, isEnabled, isChecked, action)
        (children, isSeparator) = ([], false)
    }

    public init(_ label: String, isEnabled: Bool = true, children: [FormMenuItem]) {
        (self.label, self.isEnabled, self.children) = (label, isEnabled, children)
        (shortcut, isChecked, isSeparator, action) = (nil, false, false, {})
    }

    private init() {
        (label, shortcut, isEnabled, isChecked, children, isSeparator, action) = ("", nil, false, false, [], true, {})
    }

    public static var separator: FormMenuItem { FormMenuItem() }

    /// The item with this key, also in the submenus.
    public static func find(_ shortcut: String, in items: [FormMenuItem]) -> FormMenuItem? {
        for item in items where item.isEnabled {
            if item.shortcut == shortcut { return item }
            if let found = find(shortcut, in: item.children) { return found }
        }
        return nil
    }
}

/// The open menu of a program; there is one at a time. It has the pointer
/// and the keyboard, and the forms send it every event of these.
public final class FormMenuHost {
    private unowned let context: FormContext
    private var menu: CascadeMenu?
    private var actions: [() -> Void] = []
    private var closed: () -> Void = {}
    /// Where the click was that opened the menu.
    private var origin: (x: Int, y: Int)?
    /// True when the owner used the pointer position, as a menu bar does.
    private var moved: (Int, Int) -> Bool = { _, _ in false }
    private var sideways: (Int) -> Bool = { _ in false }

    init(_ context: FormContext) { self.context = context }

    public var isOpen: Bool { menu != nil }

    /// Opens with the left upper corner at a place on the screen.
    /// - Parameters:
    ///   - moved: the pointer went there; true closes nothing and selects nothing in the menu.
    ///   - sideways: Left (-1) or Right (1) in the first level.
    public func open(_ items: [FormMenuItem], x: Int, y: Int, time: Time, moved: @escaping (Int, Int) -> Bool = { _, _ in false },
                     sideways: @escaping (Int) -> Bool = { _ in false }, closed: @escaping () -> Void = {}) {
        close()
        actions = []
        let menu = CascadeMenu(blitter: context.blitter, root: context.root, router: context.router, entries: entries(items),
                               screenWidth: context.screenWidth, screenHeight: context.screenHeight)
        menu.inputHandler = { [unowned self] in handle(&$0) }
        guard !items.isEmpty, menu.open(x: x, top: y, time: time) else {
            menu.close()
            return closed()
        }
        self.menu = menu
        (self.closed, self.moved, self.sideways) = (closed, moved, sideways)
        var rootWindow: Window = 0, child: Window = 0, rootX: Int32 = 0, rootY: Int32 = 0, windowX: Int32 = 0, windowY: Int32 = 0, state: UInt32 = 0
        XQueryPointer(context.display, context.root, &rootWindow, &child, &rootX, &rootY, &windowX, &windowY, &state)
        origin = (Int(rootX), Int(rootY))
    }

    public func close() {
        guard let open = menu else { return }
        menu = nil
        open.close()
        let closed = closed
        (self.closed, moved, sideways) = ({}, { _, _ in false }, { _ in false })
        closed()
    }

    private func entries(_ items: [FormMenuItem]) -> [CascadeMenuEntry] {
        items.map { item in
            if item.isSeparator { return .separator() }
            if !item.children.isEmpty {
                return CascadeMenuEntry(label: item.label, kind: .submenu(entries(item.children)), isEnabled: item.isEnabled)
            }
            actions.append(item.action)
            return CascadeMenuEntry(label: item.label, tag: actions.count - 1, isEnabled: item.isEnabled, isChecked: item.isChecked,
                                    shortcut: item.shortcut)
        }
    }

    /// True when the menu took the event.
    func handle(_ event: inout XEvent) -> Bool {
        guard let menu else { return false }
        var outcome = CascadeMenu.Outcome.none
        switch event.type {
        case XEventKind.motionNotify:
            let x = Int(event.xmotion.x_root), y = Int(event.xmotion.y_root)
            if !moved(x, y) { menu.pointerMoved(rootX: x, rootY: y) }
        case XEventKind.buttonPress:
            origin = nil
            outcome = menu.buttonPressed(rootX: Int(event.xbutton.x_root), rootY: Int(event.xbutton.y_root))
        case XEventKind.buttonRelease:
            let x = Int(event.xbutton.x_root), y = Int(event.xbutton.y_root)
            // The release of the very click that opened the menu chooses nothing.
            if let origin, abs(origin.x - x) < 6, abs(origin.y - y) < 6 { break }
            outcome = menu.buttonReleased(rootX: x, rootY: y)
        case XEventKind.keyPress:
            switch XLookupKeysym(&event.xkey, 0) {
            case 0xff1b: outcome = menu.key(.escape)
            case 0xff52: outcome = menu.key(.up)
            case 0xff54: outcome = menu.key(.down)
            case 0xff51: if menu.depth > 1 || !sideways(-1) { outcome = menu.key(.left) }
            case 0xff53: if menu.selectionHasCascade || !sideways(1) { outcome = menu.key(.right) }
            case 0xff0d, 0xff8d, 0x20: outcome = menu.key(.activate)
            default: break
            }
        case XEventKind.keyRelease: break
        default: return false
        }
        switch outcome {
        case .none: break
        case .close: close()
        case .activate(let entry):
            let action = actions.indices.contains(entry.tag) ? actions[entry.tag] : {}
            close()
            action()
        }
        return true
    }

    /// Selects the first item, for menus opened from the keyboard.
    func selectFirst() { _ = menu?.key(.down) }
}

/// The menu bar of a window (XmMenuBar). The menus are made when they
/// open, so that their items show the state at that moment.
public final class FormMenuBar: FormControl {
    public static let height = 26
    public typealias Menu = (title: String, items: () -> [FormMenuItem])

    private let menus: [Menu]
    private var openMenu: Int? { didSet { if openMenu != oldValue { redraw() } } }

    /// `lastAtRight` puts the last menu, Help, at the right end.
    private let lastAtRight: Bool

    public init(width: Int, _ menus: [Menu], lastAtRight: Bool = true) {
        self.menus = menus
        self.lastAtRight = lastAtRight
        super.init(PixelRect(x: 0, y: 0, width: width, height: Self.height))
    }

    private var titles: [PixelRect] {
        var x = frame.x + 4
        return menus.enumerated().map { index, menu in
            let width = Int(TextLayout.width(menu.title, size: 12).rounded(.up)) + 18
            if lastAtRight, index == menus.count - 1, index > 0 { x = max(x, frame.maxX - width - 4) }
            defer { x += width }
            return PixelRect(x: x, y: frame.y + 2, width: width, height: frame.height - 5)
        }
    }

    public override func draw(_ context: OpaquePointer, focused: Bool) {
        let style = ControlStyle.standard
        for (index, rect) in titles.enumerated() {
            if index == openMenu { CairoDrawing.fill(context, rect, style.menuSelection) }
            Controls.label(context, menus[index].title, x: Double(rect.x + 9), y: Double(rect.y + 15), size: 12,
                           color: index == openMenu ? style.menuSelectedText : style.menuText)
        }
        Controls.horizontalRule(context, x: Double(frame.x), y: Double(frame.maxY) - 0.5, width: Double(frame.width), color: style.divider)
    }

    public override func pointerDown(x: Int, y: Int, time: Time) {
        if let index = titles.firstIndex(where: { $0.contains(x: x, y: y) }) { open(index, time: time) }
    }

    private func open(_ index: Int, time: Time) {
        guard let form else { return }
        let rect = titles[index], corner = form.position
        form.context.menus.open(menus[index].items(), x: corner.x + rect.x, y: corner.y + rect.maxY, time: time, moved: { [weak self] x, y in
            guard let self, let next = self.titles.firstIndex(where: { $0.contains(x: x - corner.x, y: y - corner.y) }) else { return false }
            if next != self.openMenu { self.open(next, time: 0) }
            return true
        }, sideways: { [weak self] step in
            guard let self else { return false }
            self.open((index + step + self.menus.count) % self.menus.count, time: 0)
            self.form?.context.menus.selectFirst()
            return true
        }, closed: { [weak self] in self?.openMenu = nil })
        if form.context.menus.isOpen { openMenu = index }
    }

    /// F10 and Alt with the first letter of a title open a menu; the
    /// shortcuts of the items run them.
    func key(_ symbol: KeySym, control: Bool, alt: Bool, shift: Bool, time: Time) -> Bool {
        if symbol == 0xffc7 { // F10
            open(0, time: time)
        } else if alt, let letter = KeySymbolText.text(for: symbol)?.uppercased(),
                  let index = menus.firstIndex(where: { $0.title.uppercased().hasPrefix(letter) }) {
            open(index, time: time)
        } else {
            guard let name = Self.shortcut(symbol, control: control, alt: alt, shift: shift),
                  let item = menus.lazy.compactMap({ FormMenuItem.find(name, in: $0.items()) }).first else { return false }
            item.action()
            return true
        }
        form?.context.menus.selectFirst()
        return true
    }

    /// "Ctrl+Shift+S", "F5", "Delete": as the items write their keys.
    static func shortcut(_ symbol: KeySym, control: Bool, alt: Bool, shift: Bool) -> String? {
        let key: String
        switch symbol {
        case 0xffbe...0xffc9: key = "F\(symbol - 0xffbd)"
        case 0xffff: key = "Delete"
        case 0xff63: key = "Insert"
        default:
            guard control || alt, let text = KeySymbolText.text(for: symbol) else { return nil }
            key = text.uppercased()
        }
        return (control ? "Ctrl+" : "") + (alt ? "Alt+" : "") + (shift ? "Shift+" : "") + key
    }
}

/// A button that shows the chosen one of several values and opens them as
/// a menu (XmOptionMenu).
public final class FormOptionMenu: FormControl {
    public private(set) var labels: [String]
    public var selected: Int { didSet { if selected != oldValue { redraw() } } }
    public var onChange: (Int) -> Void = { _ in }

    public init(_ frame: PixelRect, _ labels: [String], selected: Int = 0) {
        self.labels = labels
        self.selected = selected
        super.init(frame)
    }

    public func replace(_ labels: [String], selected: Int) {
        self.labels = labels
        self.selected = selected
        redraw()
    }

    public override var acceptsFocus: Bool { true }

    public override func draw(_ context: OpaquePointer, focused: Bool) {
        let style = ControlStyle.standard
        Controls.pushButton(context, frame, label: "", enabled: isEnabled)
        let color = isEnabled ? style.text : style.disabledText
        Controls.label(context, TextLayout.fit(labels.indices.contains(selected) ? labels[selected] : "", width: frame.width - 34, size: 12),
                       x: Double(frame.x + 10), y: Double(frame.y + frame.height / 2) + 4.5, size: 12, color: color)
        let x = Double(frame.maxX - 17), y = Double(frame.y + frame.height / 2)
        CairoDrawing.setSource(context, color)
        for sign in [-1.0, 1.0] {
            cairo_move_to(context, x - 4, y + sign * 2)
            cairo_line_to(context, x + 4, y + sign * 2)
            cairo_line_to(context, x, y + sign * 6)
            cairo_close_path(context)
            cairo_fill(context)
        }
        if focused { Controls.focusRing(context, frame.insetBy(3, 3)) }
    }

    public override func pointerDown(x: Int, y: Int, time: Time) { open(time: time) }

    public override func key(_ key: FormKey) -> Bool {
        switch key.symbol {
        case .up: choose(selected - 1)
        case .down: choose(selected + 1)
        case .space: _ = activate()
        default: return false
        }
        return true
    }

    public override func activate() -> Bool {
        open(time: 0)
        form?.context.menus.selectFirst()
        return true
    }

    public override func wheel(_ lines: Int) { choose(selected + lines.signum()) }

    private func open(time: Time) {
        guard let form else { return }
        let corner = form.position
        form.context.menus.open(labels.enumerated().map { index, label in
            FormMenuItem(label, isChecked: index == selected) { [weak self] in self?.choose(index) }
        }, x: corner.x + frame.x, y: corner.y + frame.maxY, time: time)
    }

    private func choose(_ index: Int) {
        guard labels.indices.contains(index), index != selected else { return }
        selected = index
        onChange(index)
    }
}
