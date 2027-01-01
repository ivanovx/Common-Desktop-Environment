import CX11

/// Letters in key combinations.
public enum XShortcut {
    /// The letters of a PC keyboard by key code, for one with no Latin layout.
    private static let places: [UInt32: String] = [24: "qwertyuiop", 38: "asdfghjkl", 52: "zxcvbnm"]

    /// `symbol`, or when the keyboard writes Cyrillic (or Greek) now, the
    /// Latin letter of the same key: Ctrl+C is Ctrl+C in every layout.
    public static func latin(_ symbol: KeySym, _ event: XKeyEvent, _ display: OpaquePointer) -> KeySym {
        guard symbol > 0xFF, symbol < 0xFE00 || symbol > 0xFFFF, let code = KeyCode(exactly: event.keycode) else { return symbol }
        let letters: ClosedRange<KeySym> = 0x61...0x7A
        for group: Int32 in 0..<4 {
            let other = KeySym(XkbKeycodeToKeysym(display, code, group, 0))
            if letters.contains(other) { return other }
        }
        for (first, row) in places where event.keycode >= first && event.keycode < first + UInt32(row.utf8.count) {
            return KeySym(Array(row.utf8)[Int(event.keycode - first)])
        }
        return symbol
    }

    /// Whether the key is that of `letter`, small or capital.
    public static func isLetter(_ letter: Character, _ symbol: KeySym, _ event: XKeyEvent, _ display: OpaquePointer) -> Bool {
        guard let small = letter.asciiValue else { return false }
        let key = latin(symbol, event, display)
        return key == KeySym(small) || key == KeySym(small - 0x20)
    }
}
