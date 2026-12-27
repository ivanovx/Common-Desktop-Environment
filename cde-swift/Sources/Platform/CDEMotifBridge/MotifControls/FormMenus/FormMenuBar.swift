import CCairo
import CDEGeometry
import CX11
import MotifGraphics
import MotifX11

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
