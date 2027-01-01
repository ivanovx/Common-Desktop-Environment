import CX11

/// What a window property holds, copied out of Xlib's memory.
public struct XPropertyValue {
    public enum Items {
        case bytes([UInt8])
        case words([UInt32])
        /// The window has no such property, or one with 16 bits an item.
        case none
    }

    /// 0 when the window has no such property.
    public let type: Atom
    public let items: Items
    /// False when more is there than the limit let through.
    public let isComplete: Bool

    /// Nil when the server refused. `limit` is in units of 32 bits. With
    /// `deleting`, the property goes away once all of it was read.
    init?(_ display: OpaquePointer, _ window: Window, _ property: Atom, type: Atom, limit: Int, deleting: Bool) {
        var actualType: Atom = 0, format: Int32 = 0, count: UInt = 0, remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(display, window, property, 0, limit, deleting ? 1 : 0, type,
                                        &actualType, &format, &count, &remaining, &data)
        defer { if let data { XFree(data) } }
        guard status == 0 else { return nil }
        self.type = actualType
        isComplete = remaining == 0
        switch (format, data) {
        case (8, let data?): items = .bytes(Array(UnsafeBufferPointer(start: data, count: Int(count))))
        case (32, let data?):
            // Xlib keeps each item in a long.
            items = .words(data.withMemoryRebound(to: UInt.self, capacity: Int(count)) { longs in
                (0..<Int(count)).map { UInt32(truncatingIfNeeded: longs[$0]) }
            })
        default: items = .none
        }
    }

    public var bytes: [UInt8]? {
        if case .bytes(let bytes) = items { bytes } else { nil }
    }

    public var words: [UInt32]? {
        if case .words(let words) = items { words } else { nil }
    }
}
