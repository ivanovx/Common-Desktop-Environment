import CX11

/// Event-selection bits for XSelectInput / XSetWindowAttributes.event_mask.
public enum XEventMask {
    public static let keyPress = 1 << 0
    public static let keyRelease = 1 << 1
    public static let buttonPress = 1 << 2
    public static let buttonRelease = 1 << 3
    public static let enterWindow = 1 << 4
    public static let leaveWindow = 1 << 5
    public static let pointerMotion = 1 << 6
    public static let buttonMotion = 1 << 13
    public static let exposure = 1 << 15
    public static let visibilityChange = 1 << 16
    public static let structureNotify = 1 << 17
    public static let substructureNotify = 1 << 19
    public static let substructureRedirect = 1 << 20
    public static let focusChange = 1 << 21
    public static let propertyChange = 1 << 22
    public static let colormapChange = 1 << 23
}
