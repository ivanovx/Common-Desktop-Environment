/// Shared Java Desktop System / GNOME 2 era appearance tokens.
/// Kept independent of X11 so the panel and dtwm renderer can use the same palette.
public enum JDSTheme {
    public static let panelTop: UInt32 = 0xD6D6D3
    public static let panelMiddle: UInt32 = 0xBABDB6
    public static let panelBottom: UInt32 = 0x888A85
    public static let panelBorder: UInt32 = 0x555753
    public static let panelText: UInt32 = 0x2E3436
    public static let panelTextLight: UInt32 = 0xF5F5F5

    public static let taskTop: UInt32 = 0xE7E8E6
    public static let taskBottom: UInt32 = 0xC7CAC5
    public static let taskActiveTop: UInt32 = 0x729FCF
    public static let taskActiveBottom: UInt32 = 0x4E78A0

    public static let workspaceActive: UInt32 = 0x4E78A0
    public static let workspaceInactive: UInt32 = 0xC4C7C1

    public static let clockFace: UInt32 = 0xF5F5F5
    public static let clockSegment: UInt32 = 0x202428
    public static let clockSegmentOff: UInt32 = 0xD4D7D8

    public static let launch: UInt32 = 0x3E9B27
    public static let launchTop: UInt32 = 0x56B437
    public static let launchBottom: UInt32 = 0x2E7D1B
    public static let launchPressed: UInt32 = 0x256715
}
