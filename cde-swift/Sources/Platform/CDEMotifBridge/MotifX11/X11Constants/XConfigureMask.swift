import CX11

/// XConfigureWindow value-mask bits.
public enum XConfigureMask {
    public static let x = 1 << 0
    public static let y = 1 << 1
    public static let width = 1 << 2
    public static let height = 1 << 3
    public static let borderWidth = 1 << 4
    public static let sibling = 1 << 5
    public static let stackMode = 1 << 6
}
