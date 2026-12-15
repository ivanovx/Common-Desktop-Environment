/// Shared Java Desktop System / GNOME 2 era appearance tokens.
/// Kept independent of X11 so the panel and dtwm renderer can use the same palette.
public enum JDSTheme {
    public static let panelTop: UInt32 = 0xD8D9DA
    public static let panelMiddle: UInt32 = 0xC4C6C8
    public static let panelBottom: UInt32 = 0xA7AAAD
    public static let panelBorder: UInt32 = 0x64686C
    public static let panelText: UInt32 = 0x292C2F
    public static let panelTextLight: UInt32 = 0xF5F5F5

    public static let taskTop: UInt32 = 0xE2E3E4
    public static let taskBottom: UInt32 = 0xB9BBBE
    public static let taskActiveTop: UInt32 = 0x637D98
    public static let taskActiveBottom: UInt32 = 0x405A75

    public static let workspaceActive: UInt32 = 0x3F6183
    public static let workspaceInactive: UInt32 = 0xB7BABD

    public static let clockFace: UInt32 = 0x15191B
    public static let clockSegment: UInt32 = 0xE2ECE8
    public static let clockSegmentOff: UInt32 = 0x303A3C

    public static let launch: UInt32 = 0x3E9B27
    public static let launchTop: UInt32 = 0x56B437
    public static let launchBottom: UInt32 = 0x2E7D1B
    public static let launchPressed: UInt32 = 0x256715
}
