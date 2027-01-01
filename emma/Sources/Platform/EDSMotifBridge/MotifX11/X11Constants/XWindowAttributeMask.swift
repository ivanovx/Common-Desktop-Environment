import CX11

/// XSetWindowAttributes value-mask bits (CW*).
public enum XWindowAttributeMask {
    public static let backPixmap: UInt = 1 << 0
    public static let backPixel: UInt = 1 << 1
    public static let borderPixel: UInt = 1 << 3
    public static let bitGravity: UInt = 1 << 4
    public static let winGravity: UInt = 1 << 5
    public static let backingStore: UInt = 1 << 6
    public static let overrideRedirect: UInt = 1 << 9
    public static let saveUnder: UInt = 1 << 10
    public static let eventMask: UInt = 1 << 11
    public static let colormap: UInt = 1 << 13
    public static let cursor: UInt = 1 << 14
}
