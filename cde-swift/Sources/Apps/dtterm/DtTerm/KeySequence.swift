import DtTermSystem

/// Keysyms that the terminal treats itself.
enum Key {
    static let backspace: KeySym = 0xff08, tab: KeySym = 0xff09, enter: KeySym = 0xff0d, escape: KeySym = 0xff1b
    static let home: KeySym = 0xff50, left: KeySym = 0xff51, up: KeySym = 0xff52, right: KeySym = 0xff53
    static let down: KeySym = 0xff54, pageUp: KeySym = 0xff55, pageDown: KeySym = 0xff56, end: KeySym = 0xff57
    static let insert: KeySym = 0xff63, keypadEnter: KeySym = 0xff8d, delete: KeySym = 0xffff
    static let keypadDigits: ClosedRange<KeySym> = 0xffb0...0xffb9
    static let functions: ClosedRange<KeySym> = 0xffbe...0xffc9
}

/// What the keys send to the program in the terminal.
enum KeySequence {
    /// nil for keys that send the text they type.
    static func bytes(for key: KeySym, applicationCursorKeys: Bool, applicationKeypad: Bool) -> [UInt8]? {
        switch key {
        case Key.up: return cursor("A", applicationCursorKeys)
        case Key.down: return cursor("B", applicationCursorKeys)
        case Key.right: return cursor("C", applicationCursorKeys)
        case Key.left: return cursor("D", applicationCursorKeys)
        case Key.home: return Array("\u{1b}[H".utf8)
        case Key.end: return Array("\u{1b}[F".utf8)
        case Key.delete: return Array("\u{1b}[3~".utf8)
        case Key.enter, Key.keypadEnter: return [13]
        case Key.backspace: return [127]
        case Key.tab: return [9]
        case Key.functions: return function(Int(key - Key.functions.lowerBound) + 1)
        case Key.keypadDigits: return keypad(UInt8(key - Key.keypadDigits.lowerBound), applicationKeypad)
        default: return nil
        }
    }

    private static func cursor(_ letter: String, _ isApplication: Bool) -> [UInt8] {
        Array(((isApplication ? "\u{1b}O" : "\u{1b}[") + letter).utf8)
    }

    /// F1 to F4 are ESC O P to S, F5 to F12 have numbers with gaps.
    private static func function(_ number: Int) -> [UInt8] {
        if number <= 4 { return [0x1b, UInt8(ascii: "O"), UInt8(ascii: "O") + UInt8(number)] }
        return Array("\u{1b}[\([15, 17, 18, 19, 20, 21, 23, 24][number - 5])~".utf8)
    }

    /// The application keypad sends ESC O p to y for 0 to 9.
    private static func keypad(_ digit: UInt8, _ isApplication: Bool) -> [UInt8] {
        isApplication ? [0x1b, UInt8(ascii: "O"), UInt8(ascii: "p") + digit] : [UInt8(ascii: "0") + digit]
    }
}
