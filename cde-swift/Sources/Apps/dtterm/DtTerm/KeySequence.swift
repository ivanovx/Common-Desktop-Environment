import DtTermSystem
import MotifX11

/// What the keys send to the program in the terminal.
enum KeySequence {
    /// nil for keys that send the text they type.
    static func bytes(for key: KeySym, applicationCursorKeys: Bool, applicationKeypad: Bool) -> [UInt8]? {
        switch key {
        case XKey.up: return cursor("A", applicationCursorKeys)
        case XKey.down: return cursor("B", applicationCursorKeys)
        case XKey.right: return cursor("C", applicationCursorKeys)
        case XKey.left: return cursor("D", applicationCursorKeys)
        case XKey.home: return Array("\u{1b}[H".utf8)
        case XKey.end: return Array("\u{1b}[F".utf8)
        case XKey.delete: return Array("\u{1b}[3~".utf8)
        case XKey.enter, XKey.keypadEnter: return [13]
        case XKey.backSpace: return [127]
        case XKey.tab: return [9]
        case XKey.functions: return function(Int(key - XKey.functions.lowerBound) + 1)
        case XKey.keypadDigits: return keypad(UInt8(key - XKey.keypadDigits.lowerBound), applicationKeypad)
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
