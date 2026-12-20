import CX11

/// The character of a key. XLookupString knows Latin-1 only.
public enum KeySymbolText {
    /// Keysyms 0x6c0 and on have the order of KOI8.
    private static let cyrillic = Array("юабцдефгхийклмнопярстужвьызшэщчъЮАБЦДЕФГХИЙКЛМНОПЯРСТУЖВЬЫЗШЭЩЧЪ")

    public static func text(for symbol: KeySym) -> String? {
        switch symbol {
        case 0x20...0x7e, 0xa0...0xff: return Unicode.Scalar(UInt32(symbol)).map { String($0) }
        case 0x6c0...0x6ff: return String(cyrillic[Int(symbol) - 0x6c0])
        case 0x0100_0100...0x0110_ffff: return Unicode.Scalar(UInt32(symbol - 0x0100_0000)).map { String($0) }
        case 0xffaa...0xffb9: return String(Character(Unicode.Scalar(UInt8(symbol - 0xff80)))) // keypad
        case 0xff80: return " "
        default: return nil
        }
    }
}
