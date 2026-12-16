import DtTermSystem
import Glibc

final class X11Selection {
    private struct Outgoing {
        let requestor: Window
        let property: Atom
        let target: Atom
        var bytes: [UInt8]
        var offset: Int
    }

    private let display: OpaquePointer
    private let window: Window
    private let primary: Atom
    private let clipboard: Atom
    private let targets: Atom
    private let utf8: Atom
    private let text: Atom
    private let compound: Atom
    private let incr: Atom
    private let multiple: Atom
    private let timestamp: Atom
    private let atomPair: Atom
    private let property: Atom
    private var pendingSelection: Atom?
    private var fallbackTargets: [Atom] = []
    private var fallbackIndex = 0
    private var incomingINCR = false
    private var incomingBytes: [UInt8] = []
    private var incomingType: Atom = 0
    private var outgoing: [UInt64: Outgoing] = [:]
    private var primaryTime: Time = 0
    private var clipboardTime: Time = 0
    private(set) var primaryText = ""
    private(set) var clipboardText = ""

    init(display: OpaquePointer, window: Window) {
        self.display = display; self.window = window
        primary = Atom(1) // XA_PRIMARY
        clipboard = XInternAtom(display, "CLIPBOARD", 0)
        targets = XInternAtom(display, "TARGETS", 0)
        utf8 = XInternAtom(display, "UTF8_STRING", 0)
        text = XInternAtom(display, "TEXT", 0)
        compound = XInternAtom(display, "COMPOUND_TEXT", 0)
        incr = XInternAtom(display, "INCR", 0)
        multiple = XInternAtom(display, "MULTIPLE", 0)
        timestamp = XInternAtom(display, "TIMESTAMP", 0)
        atomPair = XInternAtom(display, "ATOM_PAIR", 0)
        property = XInternAtom(display, "_DTTERM_SELECTION", 0)
    }

    func ownPrimary(_ value: String, time: Time) {
        guard !value.isEmpty else { return }
        primaryText = value
        XSetSelectionOwner(display, primary, window, time)
        if XGetSelectionOwner(display, primary) == window { primaryTime = time }
    }

    func ownClipboard(_ value: String, time: Time) {
        guard !value.isEmpty else { return }
        clipboardText = value
        XSetSelectionOwner(display, clipboard, window, time)
        if XGetSelectionOwner(display, clipboard) == window { clipboardTime = time }
    }

    func pastePrimary(time: Time) { beginPaste(primary, time: time) }
    func pasteClipboard(time: Time) { beginPaste(clipboard, time: time) }

    private func beginPaste(_ selection: Atom, time: Time) {
        pendingSelection = selection
        fallbackTargets = [utf8, text, compound, Atom(31)] // XA_STRING last
        fallbackIndex = 0
        incomingINCR = false; incomingBytes.removeAll(keepingCapacity: true)
        XConvertSelection(display, selection, fallbackTargets[0], property, window, time)
        XFlush(display)
    }

    private func tryNextTarget(time: Time) {
        fallbackIndex += 1
        guard let pendingSelection, fallbackIndex < fallbackTargets.count else {
            self.pendingSelection = nil; incomingBytes.removeAll(); return
        }
        XConvertSelection(display, pendingSelection, fallbackTargets[fallbackIndex], property, window, time)
        XFlush(display)
    }

    func handle(_ event: XSelectionRequestEvent) {
        let destination = event.property == 0 ? event.target : event.property
        let value = event.selection == clipboard ? clipboardText : primaryText
        if event.target == multiple {
            let success = convertMultiple(request: event, property: destination, value: value)
            sendNotify(event, property: success ? destination : 0)
            return
        }
        let selectionTime = event.selection == clipboard ? clipboardTime : primaryTime
        let success = writeSelectionValue(target: event.target, selection: event.selection,
            value: value, selectionTime: selectionTime, requestor: event.requestor,
            destination: destination, allowINCR: true)
        sendNotify(event, property: success ? destination : 0)
    }

    private func writeSelectionValue(target: Atom, selection: Atom, value: String,
                                    selectionTime: Time, requestor: Window, destination: Atom,
                                    allowINCR: Bool) -> Bool {
        if target == targets {
            let supported = [targets, multiple, timestamp, utf8, Atom(31), text, compound]
            return supported.withUnsafeBufferPointer { atoms in
                let raw = UnsafeRawPointer(atoms.baseAddress!).assumingMemoryBound(to: UInt8.self)
                return XChangeProperty(display, requestor, destination, Atom(4), 32, 0,
                    raw, Int32(atoms.count)) != 0
            }
        }
        if target == timestamp {
            let integer = XInternAtom(display, "INTEGER", 0)
            var value = UInt(truncatingIfNeeded: selectionTime)
            return withUnsafePointer(to: &value) { raw in
                let data = UnsafeRawPointer(raw).assumingMemoryBound(to: UInt8.self)
                return XChangeProperty(display, requestor, destination, integer, 32, 0, data, 1) != 0
            }
        }
        if target == text || target == compound {
            return writeCompoundText(value, requestor: requestor, destination: destination, allowINCR: allowINCR)
        }
        if target == utf8 || target == Atom(31) {
            let encoded = target == Atom(31)
                ? value.unicodeScalars.map { $0.value <= 255 ? UInt8($0.value) : 0x3f }
                : Array(value.utf8)
            let actualTarget = target == Atom(31) ? target : utf8
            return writeOrBeginINCR(encoded, requestor: requestor, destination: destination,
                                    target: actualTarget, allowINCR: allowINCR)
        }
        return false
    }

    private func convertMultiple(request: XSelectionRequestEvent, property: Atom, value: String) -> Bool {
        guard request.property != 0 else { return false }
        var type: Atom = 0; var format: Int32 = 0
        var count: UInt = 0; var remaining: UInt = 0
        var raw: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(display, request.requestor, property, 0, 1 << 16, 0,
            Atom(0), &type, &format, &count, &remaining, &raw)
        defer { if let raw { XFree(raw) } }
        guard status == 0, (type == atomPair || type == Atom(4)), format == 32,
              remaining == 0, count >= 2, count % 2 == 0, let raw else { return false }
        let words = UnsafeRawPointer(raw).assumingMemoryBound(to: UInt.self)
        var pairs = (0..<Int(count)).map { UInt(words[$0]) }
        for index in stride(from: 0, to: pairs.count, by: 2) {
            let target = Atom(pairs[index])
            let destination = Atom(pairs[index + 1])
            let selectionTime = request.selection == clipboard ? clipboardTime : primaryTime
            let converted = destination != 0 && target != multiple && writeSelectionValue(
                target: target, selection: request.selection, value: value,
                selectionTime: selectionTime, requestor: request.requestor,
                destination: destination, allowINCR: false)
            if !converted { pairs[index + 1] = 0 }
        }
        return pairs.withUnsafeBufferPointer { values in
            let data = UnsafeRawPointer(values.baseAddress!).assumingMemoryBound(to: UInt8.self)
            return XChangeProperty(display, request.requestor, property, atomPair, 32, 0,
                                   data, Int32(values.count)) != 0
        }
    }

    private func writeCompoundText(_ value: String, requestor: Window, destination: Atom,
                                  allowINCR: Bool) -> Bool {
        var textProperty = XTextProperty()
        guard let cString = strdup(value) else { return false }
        defer { free(cString) }
        var list: UnsafeMutablePointer<CChar>? = cString
        let status: Int32 = withUnsafeMutablePointer(to: &list) { listPointer in
            Xutf8TextListToTextProperty(display, listPointer, 1, XCompoundTextStyle, &textProperty)
        }
        guard status >= 0, let data = textProperty.value else { return false }
        defer { XFree(data) }
        let bytes = Array(UnsafeBufferPointer(start: data, count: Int(textProperty.nitems)))
        return writeOrBeginINCR(bytes, requestor: requestor, destination: destination,
                                target: compound, allowINCR: allowINCR)
    }

    private func writeOrBeginINCR(_ bytes: [UInt8], requestor: Window, destination: Atom,
                                  target: Atom, allowINCR: Bool) -> Bool {
        if bytes.count <= 60_000 {
            bytes.withUnsafeBufferPointer { data in
                _ = XChangeProperty(display, requestor, destination, target, 8, 0, data.baseAddress, Int32(data.count))
            }
            return true
        }
        guard allowINCR else { return false }
        let key = outgoingKey(requestor, destination)
        outgoing[key] = Outgoing(requestor: requestor, property: destination, target: target, bytes: bytes, offset: 0)
        _ = XSelectInput(display, requestor, Int(PropertyChangeMask))
        var total = UInt(bytes.count)
        withUnsafePointer(to: &total) { raw in
            let bytes = UnsafeRawPointer(raw).assumingMemoryBound(to: UInt8.self)
            _ = XChangeProperty(display, requestor, destination, incr, 32, 0, bytes, 1)
        }
        return true
    }

    private func sendNotify(_ request: XSelectionRequestEvent, property: Atom) {
        var notify = XEvent()
        notify.xselection.type = 31; notify.xselection.display = display
        notify.xselection.requestor = request.requestor; notify.xselection.selection = request.selection
        notify.xselection.target = request.target; notify.xselection.property = property
        notify.xselection.time = request.time
        _ = XSendEvent(display, request.requestor, 0, 0, &notify)
        _ = XFlush(display)
    }

    /// Returns completed paste text. During an INCR receive, call this for each
    /// PropertyNotify(NewValue); it returns only after the owner's zero-length
    /// terminating chunk has arrived.
    func handlePaste(_ event: XSelectionEvent) -> String? {
        guard event.property != 0 else { tryNextTarget(time: event.time); return nil }
        var actualType: Atom = 0; var format: Int32 = 0
        var count: UInt = 0; var remaining: UInt = 0
        var bytes: UnsafeMutablePointer<UInt8>?
        let result = XGetWindowProperty(display, window, event.property, 0, 1 << 20, 0,
            Atom(0), &actualType, &format, &count, &remaining, &bytes)
        defer { if let bytes { XFree(bytes) } }
        guard result == 0 else { tryNextTarget(time: event.time); return nil }
        if actualType == incr {
            incomingINCR = true; incomingBytes.removeAll(keepingCapacity: true)
            incomingType = fallbackTargets.indices.contains(fallbackIndex) ? fallbackTargets[fallbackIndex] : utf8
            _ = XDeleteProperty(display, window, event.property)
            return nil
        }
        guard format == 8, remaining == 0, let bytes else {
            tryNextTarget(time: event.time); return nil
        }
        let payload = Array(UnsafeBufferPointer(start: bytes, count: Int(count)))
        guard let decoded = decode(payload, type: actualType) else { tryNextTarget(time: event.time); return nil }
        pendingSelection = nil; fallbackTargets.removeAll(); fallbackIndex = 0
        _ = XDeleteProperty(display, window, event.property)
        return decoded
    }

    func handleProperty(_ event: XPropertyEvent) -> String? {
        if event.window != window, event.state == 1 {
            let key = outgoingKey(event.window, event.atom)
            guard var transfer = outgoing[key] else { return nil }
            let end = min(transfer.bytes.count, transfer.offset + 32_768)
            let chunk = Array(transfer.bytes[transfer.offset..<end])
            if chunk.isEmpty {
                _ = XChangeProperty(display, transfer.requestor, transfer.property, transfer.target, 8, 0, nil, 0)
                outgoing.removeValue(forKey: key)
            } else {
                chunk.withUnsafeBufferPointer { data in
                    _ = XChangeProperty(display, transfer.requestor, transfer.property, transfer.target, 8, 0, data.baseAddress, Int32(data.count))
                }
                transfer.offset = end; outgoing[key] = transfer
            }
            XFlush(display)
            return nil
        }
        guard event.window == window, event.atom == property, event.state == 0, incomingINCR else { return nil }
        var actualType: Atom = 0; var format: Int32 = 0
        var count: UInt = 0; var remaining: UInt = 0
        var bytes: UnsafeMutablePointer<UInt8>?
        let result = XGetWindowProperty(display, window, property, 0, 1 << 20, 1,
            Atom(0), &actualType, &format, &count, &remaining, &bytes)
        defer { if let bytes { XFree(bytes) } }
        guard result == 0, format == 8, remaining == 0 else { return nil }
        if count == 0 {
            incomingINCR = false
            let decoded = decode(incomingBytes, type: incomingType)
            incomingBytes.removeAll(); pendingSelection = nil
            return decoded
        }
        incomingType = actualType
        if let bytes { incomingBytes.append(contentsOf: UnsafeBufferPointer(start: bytes, count: Int(count))) }
        return nil
    }

    private func decode(_ bytes: [UInt8], type: Atom) -> String? {
        if type == utf8 || type == text { return String(bytes: bytes, encoding: .utf8) }
        if type == Atom(31) { return String(decoding: bytes.map { UInt16($0) }, as: UTF16.self) }
        if type == compound {
            var property = XTextProperty()
            let storage = UnsafeMutablePointer<UInt8>.allocate(capacity: max(1, bytes.count))
            storage.initialize(from: bytes, count: bytes.count)
            property.value = storage
            property.encoding = compound
            property.format = 8
            property.nitems = UInt(bytes.count)
            defer { storage.deallocate() }
            var list: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
            var count: Int32 = 0
            guard Xutf8TextPropertyToTextList(display, &property, &list, &count) >= 0, let list else { return nil }
            defer { XFreeStringList(list) }
            guard count > 0, let item = list[0] else { return "" }
            return String(validatingUTF8: item)
        }
        return nil
    }

    private func outgoingKey(_ requestor: Window, _ property: Atom) -> UInt64 {
        (UInt64(requestor) << 32) ^ UInt64(property)
    }

    func handleClear(_ event: XSelectionClearEvent) {
        if event.selection == primary { primaryText = "" }
        if event.selection == clipboard { clipboardText = "" }
    }

    func finishPaste(_ event: XSelectionEvent) {
        // handlePaste deletes the property exactly once, including the initial
        // INCR header, to drive the ICCCM delete/new-value handshake.
    }
}
