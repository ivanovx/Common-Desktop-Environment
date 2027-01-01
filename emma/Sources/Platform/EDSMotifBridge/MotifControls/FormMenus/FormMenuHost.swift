import CX11
import MotifGraphics
import MotifX11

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
        origin = DisplayScale.pointer(context.display, root: context.root)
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
