/// Shared colors and metrics used by the Swift Motif desktop controls.
/// Kept free of X11 so desktop applications can render the same theme.
public enum MotifTheme {
    public static let controlTop: UInt32 = 0xD6D6D3
    public static let controlBottom: UInt32 = 0xBABDB6
    public static let controlBorder: UInt32 = 0x555753
    public static let controlHighlight: UInt32 = 0xF5F5F5
    public static let controlShadow: UInt32 = 0x888A85
    public static let text: UInt32 = 0x2E3436
    public static let selectedTop: UInt32 = 0x729FCF
    public static let selectedBottom: UInt32 = 0x4E78A0
    public static let selectedText: UInt32 = 0xFFFFFF

    // Classic Java/Swing-era blue title bar, with a steel-blue inactive frame.
    public static let activeTitleTop: UInt32 = 0x8CB4F0
    public static let activeTitleBottom: UInt32 = 0x4F78BF
    public static let inactiveTitleTop: UInt32 = 0xE3E9F2
    public static let inactiveTitleBottom: UInt32 = 0xAAB9CE
    public static let titleText: UInt32 = 0xFFFFFF

    public static let menuBarHeight = 26
    public static let menuItemMinimumHeight = 22
    public static let dialogInset = 14
}
