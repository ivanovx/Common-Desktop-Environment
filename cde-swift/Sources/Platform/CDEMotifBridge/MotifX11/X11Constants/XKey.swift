/// Keysyms that programs act on (keysymdef.h).
public enum XKey {
    public static let space: UInt = 0x20
    public static let leftTab: UInt = 0xFE20
    public static let backSpace: UInt = 0xFF08
    public static let tab: UInt = 0xFF09
    public static let enter: UInt = 0xFF0D
    public static let escape: UInt = 0xFF1B
    public static let home: UInt = 0xFF50
    public static let left: UInt = 0xFF51
    public static let up: UInt = 0xFF52
    public static let right: UInt = 0xFF53
    public static let down: UInt = 0xFF54
    public static let pageUp: UInt = 0xFF55
    public static let pageDown: UInt = 0xFF56
    public static let end: UInt = 0xFF57
    public static let insert: UInt = 0xFF63
    public static let menu: UInt = 0xFF67
    public static let keypadEnter: UInt = 0xFF8D
    public static let keypadDigits: ClosedRange<UInt> = 0xFFB0...0xFFB9
    public static let functions: ClosedRange<UInt> = 0xFFBE...0xFFC9
    public static let f2: UInt = 0xFFBF
    public static let f3: UInt = 0xFFC0
    public static let f5: UInt = 0xFFC2
    public static let f10: UInt = 0xFFC7
    public static let delete: UInt = 0xFFFF
}
