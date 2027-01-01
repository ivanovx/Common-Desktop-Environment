import DtTermSystem
import MotifX11

/// What the keys send to the program in the terminal.
enum KeySequence {
    /// nil for keys that send the text they type.
    static func bytes(for key: KeySym, applicationCursorKeys: Bool) -> [UInt8]? {
        switch withoutKeypad(key) {
        case XKey.up: return cursor("A", applicationCursorKeys)
        case XKey.down: return cursor("B", applicationCursorKeys)
        case XKey.right: return cursor("C", applicationCursorKeys)
        case XKey.left: return cursor("D", applicationCursorKeys)
        case XKey.home: return cursor("H", applicationCursorKeys)
        case XKey.end: return cursor("F", applicationCursorKeys)
        case XKey.delete: return Array("\u{1b}[3~".utf8)
        case XKey.insert: return Array("\u{1b}[2~".utf8)
        case XKey.pageUp: return Array("\u{1b}[5~".utf8)
        case XKey.pageDown: return Array("\u{1b}[6~".utf8)
        case XKey.leftTab: return Array("\u{1b}[Z".utf8)
        case XKey.enter, XKey.keypadEnter: return [13]
        case XKey.backSpace: return [127]
        case XKey.tab: return [9]
        case XKey.functions: return function(Int(key - XKey.functions.lowerBound) + 1)
        case XKey.keypadDigits: return [UInt8(ascii: "0") + UInt8(key - XKey.keypadDigits.lowerBound)]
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

    /// Without Num Lock the keypad has the arrows and the keys around them
    /// (XK_KP_Home and so on). With it the digits are digits, as in xterm.
    private static func withoutKeypad(_ key: KeySym) -> KeySym {
        switch key {
        case 0xFF95...0xFF9C:
            return [XKey.home, XKey.left, XKey.up, XKey.right, XKey.down, XKey.pageUp, XKey.pageDown, XKey.end][Int(key - 0xFF95)]
        case 0xFF9E: return XKey.insert
        case 0xFF9F: return XKey.delete
        default: return key
        }
    }
}
