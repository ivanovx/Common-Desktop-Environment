import CCairo
import MotifGraphics
import MotifScreen
import MotifX11

/// The dialog on the locked screen: who has locked it, and the password.
final class LockDialog: ScreenDialog {
    enum Action: Equatable { case unlock(password: String), typed, nextLayout }
    enum Item: CaseIterable { case password, layout, unlock, clear }

    private static let width = 380

    let user: String
    private let title: String
    private let picture: OpaquePointer?
    var perform: (Action) -> Void = { _ in }

    var needsDisplay = true
    var cursorVisible = true { didSet { if cursorVisible != oldValue { needsDisplay = true } } }
    var isBusy = false { didSet { if isBusy != oldValue { needsDisplay = true } } }
    var message = "" { didSet { if message != oldValue { needsDisplay = true } } }
    /// "US"; nil when the keyboard has one layout.
    var layout: String? { didSet { if layout != oldValue { needsDisplay = true } } }

    private(set) var password = TextField()
    private(set) var focus = Item.password
    private var capsLock = false
    private var hovered: Item?
    private var pressed: Item?

    /// `picture` is a Cairo surface, which the dialog keeps.
    init(user: String, title: String, picture: OpaquePointer?) {
        (self.user, self.title, self.picture) = (user, title, picture)
    }

    func clear() {
        password.wipe()
        needsDisplay = true
    }

    // MARK: layout

    let size = DialogFrame.size(client: LockDialog.width, 178)

    private func area(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> Area {
        let client = DialogFrame.client(width: size.width, height: size.height)
        return Area(x: client.x + x, y: client.y + y, width: width, height: height)
    }

    func frame(of item: Item) -> Area {
        switch item {
        case .password: return area(98, 66, layout == nil ? 268 : 224, 24)
        case .layout: return layout == nil ? .zero : area(328, 66, 38, 24)
        case .unlock: return area(98, 132, 96, 28)
        case .clear: return area(200, 132, 80, 28)
        }
    }

    private var items: [Item] { Item.allCases.filter { !frame(of: $0).isEmpty } }

    // MARK: drawing

    func draw(_ context: OpaquePointer) {
        let p = Painter(context)
        p.window(Area(x: 0, y: 0, width: size.width, height: size.height), title: "Screen Locked")
        p.face(picture, in: area(16, 16, 66, 66), isRoot: user == "root")
        p.font(16, bold: true)
        p.label(title, in: area(98, 14, 268, 22))
        p.font()
        p.label("Type your password to go on.", in: area(98, 38, 268, 20), color: Painter.text)

        let hidden = password.characters.map { _ in Character("•") }
        p.field(hidden, cursor: password.cursor, in: frame(of: .password), focused: focus == .password,
                showsCursor: cursorVisible && !isBusy)
        if let layout { drawButton(p, .layout, layout) }

        p.font(12, bold: true)
        let line = area(16, 98, Self.width - 32, 20)
        if isBusy {
            p.label("Checking…", in: line, align: .center)
        } else if !message.isEmpty {
            p.label(message, in: line, align: .center, color: Painter.error)
        } else if capsLock {
            p.label("Caps Lock is on", in: line, align: .center)
        }
        drawButton(p, .unlock, "Unlock", style: .launch, enabled: !isBusy)
        drawButton(p, .clear, "Clear", enabled: !isBusy)
    }

    private func drawButton(_ p: Painter, _ item: Item, _ title: String, style: Painter.ButtonStyle = .normal, enabled: Bool = true) {
        p.button(title, in: frame(of: item), style: style, pressed: pressed == item && hovered == item,
                 hovered: hovered == item, focused: focus == item, enabled: enabled)
    }

    // MARK: input

    func key(_ key: KeyInput) {
        needsDisplay = true
        cursorVisible = true
        capsLock = key.capsLock
        perform(.typed)
        switch key.symbol {
        case XKey.enter, XKey.keypadEnter:
            // The key that has woken the screen is no attempt. The button is:
            // there are users without a password.
            if focus != .password { activate(focus) } else if !password.characters.isEmpty { activate(.unlock) }
        case XKey.escape: activate(.clear)
        case XKey.tab: moveFocus(key.shift ? -1 : 1)
        case XKey.leftTab: moveFocus(-1)
        case XKey.space where focus != .password: activate(focus)
        default:
            guard !isBusy, KeySymbolText.character(for: key.symbol) != nil || focus == .password else { return }
            // Whatever has the focus: the password is what one types here.
            focus = .password
            if password.handle(key) { message = "" }
        }
    }

    private func moveFocus(_ step: Int) {
        let order = items
        focus = order[((order.firstIndex(of: focus) ?? 0) + step + order.count) % order.count]
    }

    private func activate(_ item: Item) {
        guard !isBusy else { return }
        switch item {
        case .unlock: perform(.unlock(password: password.text))
        case .clear:
            message = ""
            clear()
        case .layout: perform(.nextLayout)
        case .password: break
        }
        focus = .password
    }

    func pointer(_ event: PointerEvent, x: Int, y: Int) {
        let target = items.first { frame(of: $0).contains(x: x, y: y) }
        if target != hovered { needsDisplay = true }
        hovered = target
        switch event {
        case .press:
            pressed = target
            needsDisplay = true
        case .release:
            if let target, target == pressed { activate(target) }
            pressed = nil
            needsDisplay = true
        case .motion, .scrollUp, .scrollDown: break
        }
    }
}
