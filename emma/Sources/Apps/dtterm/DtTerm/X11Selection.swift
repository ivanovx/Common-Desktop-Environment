import DtTermSystem
import Glibc
import MotifX11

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
    private let props: XProperties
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
        props = XProperties(display: display, utf8String: utf8)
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

    /// The text when this window has it itself; otherwise it comes later, from
    /// `handlePaste` or `handleProperty`.
    func pastePrimary(time: Time) -> String? { paste(primary, own: primaryText, time: time) }
    func pasteClipboard(time: Time) -> String? { paste(clipboard, own: clipboardText, time: time) }

    private func paste(_ selection: Atom, own: String, time: Time) -> String? {
        if !own.isEmpty, XGetSelectionOwner(display, selection) == window { return own }
        beginPaste(selection, time: time)
        return nil
    }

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
            return props.writeAtoms(supported, to: requestor, property: destination)
        }
        if target == timestamp {
            let integer = XInternAtom(display, "INTEGER", 0)
            return props.writeLongs([Int(truncatingIfNeeded: selectionTime)], to: requestor, property: destination, type: integer)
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
        guard let list = props.read(from: request.requestor, property: property, limit: 1 << 16), list.isComplete,
              list.type == atomPair || list.type == XPredefinedAtom.atom, let words = list.words,
              words.count >= 2, words.count % 2 == 0 else { return false }
        var pairs = words.map { Int($0) }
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
        return props.writeLongs(pairs, to: request.requestor, property: property, type: atomPair)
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
            return props.writeBytes(bytes, to: requestor, property: destination, type: target)
        }
        guard allowINCR else { return false }
        let key = outgoingKey(requestor, destination)
        outgoing[key] = Outgoing(requestor: requestor, property: destination, target: target, bytes: bytes, offset: 0)
        _ = XSelectInput(display, requestor, Int(PropertyChangeMask))
        props.writeLongs([bytes.count], to: requestor, property: destination, type: incr)
        return true
    }

    private func sendNotify(_ request: XSelectionRequestEvent, property: Atom) {
        props.sendSelectionNotify(to: request, property: property)
        _ = XFlush(display)
    }

    /// Returns completed paste text. During an INCR receive, call this for each
    /// PropertyNotify(NewValue); it returns only after the owner's zero-length
    /// terminating chunk has arrived.
    func handlePaste(_ event: XSelectionEvent) -> String? {
        guard event.property != 0 else { tryNextTarget(time: event.time); return nil }
        guard let value = props.read(from: window, property: event.property, limit: 1 << 20) else {
            tryNextTarget(time: event.time); return nil
        }
        if value.type == incr {
            incomingINCR = true; incomingBytes.removeAll(keepingCapacity: true)
            incomingType = fallbackTargets.indices.contains(fallbackIndex) ? fallbackTargets[fallbackIndex] : utf8
            _ = XDeleteProperty(display, window, event.property)
            return nil
        }
        guard value.isComplete, let payload = value.bytes, let decoded = decode(payload, type: value.type) else { tryNextTarget(time: event.time); return nil }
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
            // An empty part tells the reader that it was the last one.
            props.writeBytes(chunk, to: transfer.requestor, property: transfer.property, type: transfer.target)
            transfer.offset = end
            outgoing[key] = chunk.isEmpty ? nil : transfer
            XFlush(display)
            return nil
        }
        guard event.window == window, event.atom == property, event.state == 0, incomingINCR else { return nil }
        guard let value = props.read(from: window, property: property, limit: 1 << 20, deleting: true),
              value.isComplete, let part = value.bytes else { return nil }
        if part.isEmpty {
            incomingINCR = false
            let decoded = decode(incomingBytes, type: incomingType)
            incomingBytes.removeAll(); pendingSelection = nil
            return decoded
        }
        incomingType = value.type
        incomingBytes += part
        return nil
    }

    private func decode(_ bytes: [UInt8], type: Atom) -> String? {
        if type == utf8 || type == text { return String(decoding: bytes, as: UTF8.self) }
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
}
