import CCairo
import CX11
import MotifTheme
import MotifX11

/// A key press as the controls of a form see it.
public struct FormKey: Sendable {
    public enum Symbol: Sendable, Equatable {
        case left, right, up, down, pageUp, pageDown, home, end, space, backspace, delete, other
    }
    public var symbol: Symbol
    /// What the key types, if anything.
    public var text: String?
    public var isShift = false
    /// The letter of Ctrl with a letter, in lower case.
    public var command: Character?

    public init(_ symbol: Symbol, text: String? = nil) {
        self.symbol = symbol
        self.text = text
    }

    init(keysym: KeySym, isControl: Bool, isAlt: Bool, isShift: Bool) {
        // XK_Left, XK_KP_Left, ...
        symbol = switch keysym {
        case 0xff51, 0xff96: .left
        case 0xff52, 0xff97: .up
        case 0xff53, 0xff98: .right
        case 0xff54, 0xff99: .down
        case 0xff55, 0xff9a: .pageUp
        case 0xff56, 0xff9b: .pageDown
        case 0xff50, 0xff95: .home
        case 0xff57, 0xff9c: .end
        case 0x20: .space
        case 0xff08: .backspace
        case 0xffff, 0xff9f: .delete
        default: .other
        }
        self.isShift = isShift
        let typed = KeySymbolText.text(for: keysym)
        text = isControl || isAlt ? nil : typed
        // Ctrl+Insert and Shift+Insert are the older names of copy and paste.
        command = keysym == 0xff63 && isControl != isShift ? (isControl ? "c" : "v") : isControl ? typed?.lowercased().first : nil
    }
}
