import CX11

/// Xlib event types used by Motif clients and the window manager.
public enum XEventKind {
    public static let keyPress: Int32 = 2
    public static let keyRelease: Int32 = 3
    public static let buttonPress: Int32 = 4
    public static let buttonRelease: Int32 = 5
    public static let motionNotify: Int32 = 6
    public static let enterNotify: Int32 = 7
    public static let leaveNotify: Int32 = 8
    public static let focusIn: Int32 = 9
    public static let focusOut: Int32 = 10
    public static let expose: Int32 = 12
    public static let graphicsExpose: Int32 = 13
    public static let noExpose: Int32 = 14
    public static let destroyNotify: Int32 = 17
    public static let unmapNotify: Int32 = 18
    public static let mapNotify: Int32 = 19
    public static let mapRequest: Int32 = 20
    public static let reparentNotify: Int32 = 21
    public static let configureNotify: Int32 = 22
    public static let configureRequest: Int32 = 23
    public static let propertyNotify: Int32 = 28
    public static let selectionClear: Int32 = 29
    public static let selectionRequest: Int32 = 30
    public static let selectionNotify: Int32 = 31
    public static let colormapNotify: Int32 = 32
    public static let clientMessage: Int32 = 33
}
