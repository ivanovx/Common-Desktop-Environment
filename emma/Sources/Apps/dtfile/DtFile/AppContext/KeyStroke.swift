import CX11
import DtFileCore
import DtPanelCore
import MotifControls
import MotifGraphics
import MotifX11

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
        shift = state & XModifierMask.shift != 0
        control = state & XModifierMask.control != 0
        alt = state & XModifierMask.alt != 0
        text = control || alt ? nil : KeyText.text(keysym: typed)
        // Keypad keys act as what they show with the current Num Lock state.
        let navigation: [UInt: UInt] = [0xFF95: XKey.home, 0xFF96: XKey.left, 0xFF97: XKey.up, 0xFF98: XKey.right,
                                        0xFF99: XKey.down, 0xFF9C: XKey.end, 0xFF9F: XKey.delete,
                                        XKey.keypadEnter: XKey.enter]
        symbol = navigation[typed] ?? XShortcut.latin(symbol, event.xkey, event.xkey.display)
        time = event.xkey.time
    }
}
