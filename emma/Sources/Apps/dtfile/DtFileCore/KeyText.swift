/// X keysyms to text. Covers Latin-1, the Unicode keysyms (0x01xxxxxx) and
/// the legacy Cyrillic block that the Bulgarian and Russian layouts send.
public enum KeyText {
    public static func text(keysym: UInt) -> String? {
        switch keysym {
        case 0x20...0x7E, 0xA0...0xFF:
            return UnicodeScalar(UInt32(keysym)).map { String(Character($0)) }
        case 0x0100_0100...0x0110_FFFF:
            return UnicodeScalar(UInt32(keysym & 0xFF_FFFF)).map { String(Character($0)) }
        case 0x06C0...0x06DF:
            return String(cyrillic[Int(keysym - 0x06C0)])
        case 0x06E0...0x06FF:
            return String(cyrillic[Int(keysym - 0x06E0)]).uppercased()
        case 0xFFAA...0xFFB9: // keypad * + , - . / 0-9
            return UnicodeScalar(UInt32(keysym - 0xFF80)).map { String(Character($0)) }
        case 0x20AC:
            return "€"
        default:
            return nil
        }
    }

    /// KOI8-R order, as the keysym values were defined.
    private static let cyrillic = Array("юабцдефгхийклмнопярстужвьызшэщчъ")
}
