import CX11

/// Typed access to window properties (ICCCM/EWMH helpers shared by the
/// window manager and Motif clients). All calls belong to the X thread.
public struct XProperties {
    public let display: OpaquePointer
    public let utf8String: Atom

    public init(display: OpaquePointer, utf8String: Atom) {
        self.display = display
        self.utf8String = utf8String
    }

    // MARK: Format 32

    /// Writes `values` as a format-32 property. An empty list writes an
    /// empty property (EWMH distinguishes "empty" from "absent").
    public func writeLongs(_ values: [Int], to window: Window, property: Atom, type: Atom) {
        values.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(
                display, window, property, type, 32, 0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            )
        }
    }

    public func writeAtoms(_ atoms: [Atom], to window: Window, property: Atom) {
        writeLongs(atoms.map { Int($0) }, to: window, property: property, type: XPredefinedAtom.atom)
    }

    public func writeWindows(_ windows: [Window], to window: Window, property: Atom) {
        writeLongs(windows.map { Int($0) }, to: window, property: property, type: XPredefinedAtom.window)
    }

    public func writeCardinals(_ values: [Int], to window: Window, property: Atom) {
        writeLongs(values, to: window, property: property, type: XPredefinedAtom.cardinal)
    }

    /// Reads a format-32 property. `type` 0 (AnyPropertyType) accepts any
    /// type. Values are truncated to 32 bits as the protocol defines them.
    public func readLongs(from window: Window, property: Atom, type: Atom, limit: Int) -> [Int] {
        var actualType: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, window, property, 0, limit, 0, type,
            &actualType, &format, &count, &remaining, &data
        )
        defer { if let data { XFree(data) } }
        guard status == 0, actualType != 0, type == 0 || actualType == type,
              format == 32, let data else { return [] }
        return data.withMemoryRebound(to: UInt.self, capacity: Int(count)) { pointer in
            (0..<Int(count)).map { Int(pointer[$0] & UInt(UInt32.max)) }
        }
    }

    public func readAtoms(from window: Window, property: Atom, limit: Int = 64) -> [Atom] {
        readLongs(from: window, property: property, type: XPredefinedAtom.atom, limit: limit).map { Atom($0) }
    }

    /// Reads a large format-32 CARDINAL array (e.g. _NET_WM_ICON) in one
    /// request, preserving the full 32-bit unsigned values.
    public func readCardinalArray(from window: Window, property: Atom, limit: Int) -> [UInt32] {
        var actualType: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, window, property, 0, limit, 0, XPredefinedAtom.cardinal,
            &actualType, &format, &count, &remaining, &data
        )
        defer { if let data { XFree(data) } }
        guard status == 0, actualType == XPredefinedAtom.cardinal, format == 32, let data else { return [] }
        return data.withMemoryRebound(to: UInt.self, capacity: Int(count)) { pointer in
            (0..<Int(count)).map { UInt32(truncatingIfNeeded: pointer[$0]) }
        }
    }

    public func writeCardinal(_ value: Int, to window: Window, property: Atom) {
        writeCardinals([value], to: window, property: property)
    }

    public func readCardinal(from window: Window, property: Atom) -> Int? {
        readLongs(from: window, property: property, type: XPredefinedAtom.cardinal, limit: 1).first
    }

    // MARK: Format 8

    public func writeUtf8(_ value: String, to window: Window, property: Atom) {
        let bytes = Array(value.utf8)
        bytes.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(display, window, property, utf8String, 8, 0, buffer.baseAddress, Int32(buffer.count))
        }
    }

    /// Writes NUL-separated UTF-8 strings (e.g. _NET_DESKTOP_NAMES).
    public func writeUtf8List(_ values: [String], to window: Window, property: Atom) {
        var bytes: [UInt8] = []
        for value in values {
            bytes.append(contentsOf: value.utf8)
            bytes.append(0)
        }
        bytes.withUnsafeBufferPointer { buffer in
            _ = XChangeProperty(display, window, property, utf8String, 8, 0, buffer.baseAddress, Int32(buffer.count))
        }
    }

    /// Raw bytes of a format-8 property of any type.
    public func readBytes(from window: Window, property: Atom, limit: Int = 4096) -> [UInt8]? {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, window, property, 0, limit, 0, 0,
            &type, &format, &count, &remaining, &data
        )
        defer { if let data { XFree(data) } }
        guard status == 0, format == 8, count > 0, let data else { return nil }
        return Array(UnsafeBufferPointer(start: data, count: Int(count)))
    }

    /// First NUL-terminated string of a format-8 property.
    public func readString(from window: Window, property: Atom) -> String? {
        guard let bytes = readBytes(from: window, property: property) else { return nil }
        return bytes.split(separator: 0, omittingEmptySubsequences: true).first
            .map { String(decoding: $0, as: UTF8.self) }
    }

    /// All NUL-separated strings of a format-8 property (WM_COMMAND).
    public func readStringList(from window: Window, property: Atom, limit: Int = 65_536) -> [String] {
        guard let bytes = readBytes(from: window, property: property, limit: limit) else { return [] }
        return bytes.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: Messages

    /// Sends a format-32 ClientMessage.
    public func sendClientMessage(to destination: Window, window: Window, type: Atom,
                                  data: (Int, Int, Int, Int, Int), mask: Int = 0, propagate: Bool = false) {
        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.display = display
        event.xclient.window = window
        event.xclient.message_type = type
        event.xclient.format = 32
        event.xclient.data.l = data
        XSendEvent(display, destination, propagate ? 1 : 0, mask, &event)
    }
}
