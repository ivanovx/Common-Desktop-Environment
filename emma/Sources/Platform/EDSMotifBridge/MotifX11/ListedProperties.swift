import CX11

/// The names of the properties of one window. While they are held, reading a
/// property that the window does not have costs no question to the server; a
/// new window has few of the twenty that a window manager looks for.
///
/// Whoever holds them must have asked for PropertyNotify before, so that a
/// property that comes later is not missed.
final class ListedProperties {
    private var window: Window = 0
    private var names: Set<Atom> = []

    func hold(_ display: OpaquePointer, _ window: Window) {
        var count: Int32 = 0
        let list = XListProperties(display, window, &count)
        defer { if let list { XFree(list) } }
        self.window = window
        names = Set(UnsafeBufferPointer(start: list, count: list == nil ? 0 : Int(count)))
    }

    func release() {
        window = 0
        names.removeAll(keepingCapacity: true)
    }

    /// `property` of `window` is being written.
    func add(_ property: Atom, of window: Window) {
        if window == self.window { names.insert(property) }
    }

    /// True when the window is known not to have the property.
    func lacks(_ property: Atom, of window: Window) -> Bool {
        window == self.window && !names.contains(property)
    }
}
