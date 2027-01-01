import CX11

/// Typed access to window properties (ICCCM/EWMH helpers shared by the
/// window manager and Motif clients). All calls belong to the X thread.
public struct XProperties {
    public let display: OpaquePointer
    public let utf8String: Atom
    private let listed = ListedProperties()

    public init(display: OpaquePointer, utf8String: Atom) {
        self.display = display
        self.utf8String = utf8String
    }

    /// The value as it is; the functions below read the usual kinds of it.
    /// `type` 0 (AnyPropertyType) accepts any type.
    public func read(from window: Window, property: Atom, type: Atom = 0, limit: Int,
                     deleting: Bool = false) -> XPropertyValue? {
        guard mayHave(property, on: window) else { return nil }
        return XPropertyValue(display, window, property, type: type, limit: limit, deleting: deleting)
    }

    /// Runs `body`, which reads many properties of `window`, with one question
    /// to the server for all that the window does not have. PropertyNotify
    /// must have been selected on the window.
    public func listing<Result>(_ window: Window, _ body: () -> Result) -> Result {
        listed.hold(display, window)
        defer { listed.release() }
        return body()
    }

    /// False when it is known, inside `listing`, that the property is absent.
    public func mayHave(_ property: Atom, on window: Window) -> Bool {
        !listed.lacks(property, of: window)
    }

    // MARK: Format 32

    /// Writes `values` as a format-32 property. An empty list writes an
    /// empty property (EWMH distinguishes "empty" from "absent").
    /// False when the server cannot take it (`XChangeProperty`).
    @discardableResult
    public func writeLongs(_ values: [Int], to window: Window, property: Atom, type: Atom) -> Bool {
        listed.add(property, of: window)
        return values.withUnsafeBufferPointer { buffer in
            XChangeProperty(
                display, window, property, type, 32, 0,
                buffer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                Int32(buffer.count)
            ) != 0
        }
    }

    @discardableResult
    public func writeAtoms(_ atoms: [Atom], to window: Window, property: Atom) -> Bool {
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
        words(from: window, property: property, type: type, limit: limit).map { Int($0) }
    }

    private func words(from window: Window, property: Atom, type: Atom, limit: Int) -> [UInt32] {
        guard let value = read(from: window, property: property, type: type, limit: limit),
              type == 0 || value.type == type else { return [] }
        return value.words ?? []
    }

    public func readAtoms(from window: Window, property: Atom, limit: Int = 64) -> [Atom] {
        readLongs(from: window, property: property, type: XPredefinedAtom.atom, limit: limit).map { Atom($0) }
    }

    /// Reads a large format-32 CARDINAL array (e.g. _NET_WM_ICON) in one
    /// request, preserving the full 32-bit unsigned values.
    public func readCardinalArray(from window: Window, property: Atom, limit: Int) -> [UInt32] {
        words(from: window, property: property, type: XPredefinedAtom.cardinal, limit: limit)
    }

    public func writeCardinal(_ value: Int, to window: Window, property: Atom) {
        writeCardinals([value], to: window, property: property)
    }

    public func readCardinal(from window: Window, property: Atom) -> Int? {
        readLongs(from: window, property: property, type: XPredefinedAtom.cardinal, limit: 1).first
    }

    // MARK: Format 8

    @discardableResult
    public func writeBytes(_ bytes: [UInt8], to window: Window, property: Atom, type: Atom,
                           appending: Bool = false) -> Bool {
        listed.add(property, of: window)
        return bytes.withUnsafeBufferPointer { buffer in
            XChangeProperty(display, window, property, type, 8, appending ? PropModeAppend : PropModeReplace,
                            buffer.baseAddress, Int32(buffer.count)) != 0
        }
    }

    public func writeUtf8(_ value: String, to window: Window, property: Atom) {
        writeBytes(Array(value.utf8), to: window, property: property, type: utf8String)
    }

    /// Writes NUL-separated UTF-8 strings (e.g. _NET_DESKTOP_NAMES).
    public func writeUtf8List(_ values: [String], to window: Window, property: Atom) {
        writeBytes(values.flatMap { Array($0.utf8) + [0] }, to: window, property: property, type: utf8String)
    }

    /// Raw bytes of a format-8 property of any type.
    public func readBytes(from window: Window, property: Atom, limit: Int = 4096) -> [UInt8]? {
        read(from: window, property: property, limit: limit)?.bytes.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The fields between the NULs of a format-8 property, the empty ones too.
    public func readFields(from window: Window, property: Atom) -> [String] {
        (readBytes(from: window, property: property) ?? []).split(separator: 0, omittingEmptySubsequences: false)
            .map { String(decoding: $0, as: UTF8.self) }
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
    @discardableResult
    public func sendClientMessage(to destination: Window, window: Window, type: Atom,
                                  data: (Int, Int, Int, Int, Int), mask: Int = 0, propagate: Bool = false) -> Bool {
        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.display = display
        event.xclient.window = window
        event.xclient.message_type = type
        event.xclient.format = 32
        event.xclient.data.l = data
        return XSendEvent(display, destination, propagate ? 1 : 0, mask, &event) != 0
    }

    /// Answers a request for a selection; `property` 0 refuses it.
    public func sendSelectionNotify(to request: XSelectionRequestEvent, property: Atom) {
        var event = XEvent()
        event.xselection.type = XEventKind.selectionNotify
        event.xselection.display = display
        event.xselection.requestor = request.requestor
        event.xselection.selection = request.selection
        event.xselection.target = request.target
        event.xselection.property = property
        event.xselection.time = request.time
        XSendEvent(display, request.requestor, 0, 0, &event)
    }
}
