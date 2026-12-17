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

/// XCreateWindow class argument.
public enum X11WindowClass {
    public static let inputOutput: UInt32 = 1
    public static let inputOnly: UInt32 = 2
}

/// XSetWindowAttributes value-mask bits (CW*).
public enum XWindowAttributeMask {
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

/// Predefined atoms of the core protocol (Xatom.h).
public enum XPredefinedAtom {
    public static let atom: Atom = 4
    public static let cardinal: Atom = 6
    public static let pixmap: Atom = 20
    public static let string: Atom = 31
    public static let window: Atom = 33
    public static let wmHints: Atom = 35
    public static let wmName: Atom = 39
    public static let wmNormalHints: Atom = 40
}
