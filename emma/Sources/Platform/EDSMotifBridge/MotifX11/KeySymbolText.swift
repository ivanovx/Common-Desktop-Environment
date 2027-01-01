/// The character of a key. XLookupString knows Latin-1 only.
public enum KeySymbolText {
    /// Keysyms 0x6C0...0x6DF have the order of KOI8; the capitals follow them.
    private static let cyrillic = Array("юабцдефгхийклмнопярстужвьызшэщчъ".unicodeScalars)
    /// Keysyms from 0x6A1 on: Serbian, Macedonian, Ukrainian, Belarusian.
    private static let otherCyrillic = Array("ђѓёєѕіїјљњћќґўџ".unicodeScalars)

    /// Nil for a key without a character. Xlib has applied the layout already.
    public static func character(for symbol: UInt) -> Character? {
        func make(_ value: UInt) -> Character? {
            UInt32(exactly: value).flatMap(Unicode.Scalar.init).map(Character.init)
        }
        func upper(_ scalar: Unicode.Scalar) -> Character? { Character(scalar).uppercased().first }
        switch symbol {
        case 0x20...0x7E, 0xA0...0xFF: return make(symbol)
        case 0x0100_0100...0x0110_FFFF: return make(symbol - 0x0100_0000)
        case 0xFF80: return " "
        case 0xFFAA...0xFFB9: return make(symbol - 0xFF80) // keypad
        case 0x6C0...0x6DF: return Character(cyrillic[Int(symbol - 0x6C0)])
        case 0x6E0...0x6FF: return upper(cyrillic[Int(symbol - 0x6E0)])
        case 0x6A1...0x6AF: return Character(otherCyrillic[Int(symbol - 0x6A1)])
        case 0x6B1...0x6BF: return upper(otherCyrillic[Int(symbol - 0x6B1)])
        case 0x20AC: return "€"
        default: return nil
        }
    }

    public static func text(for symbol: UInt) -> String? { character(for: symbol).map { String($0) } }
}
