import CX11

/// Where the pointer is, in pixels of the screen (not logical ones).
public struct XPointer {
    /// The child of the root window under it; 0 for none.
    public let child: Window
    public let x: Int
    public let y: Int
    /// Modifier keys and buttons that are down.
    public let state: UInt32

    /// Nil when the pointer is on another screen.
    public init?(display: OpaquePointer, root: Window) {
        var rootWindow: Window = 0, child: Window = 0, state: UInt32 = 0
        var rootX: Int32 = 0, rootY: Int32 = 0, x: Int32 = 0, y: Int32 = 0
        let isHere = XQueryPointer(display, root, &rootWindow, &child, &rootX, &rootY, &x, &y, &state) != 0
        self.child = child
        self.x = Int(rootX)
        self.y = Int(rootY)
        self.state = state
        if !isHere { return nil }
    }

    /// One of the five buttons is down.
    public var hasButton: Bool { state & 0x1F00 != 0 }
}
