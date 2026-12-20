import CX11
import MotifX11

/// Text on the CLIPBOARD (copy and paste) and the PRIMARY selection (mark
/// and middle button), as ICCCM has them. A window of its own owns both, so
/// closing a form does not lose the text.
public final class FormClipboard: XEventTarget {
    public enum Selection: Sendable { case clipboard, primary }

    private let display: OpaquePointer, window: Window
    private let atoms: AtomTable
    private var owned: [Selection: String] = [:]
    /// The paste that waits for its owner's answer.
    private var waiting: (selection: Selection, isFallback: Bool, receive: (String) -> Void)?
    /// A large paste that comes in parts (INCR).
    private var parts: [UInt8]?
    private static let limit = 8 << 20

    init(display: OpaquePointer, root: Window, router: XEventRouter) {
        self.display = display
        atoms = AtomTable(display: display, names: ["CLIPBOARD", "TARGETS", "UTF8_STRING", "INCR", "_DT_FORM_PASTE"])
        window = XCreateSimpleWindow(display, root, -10, -10, 1, 1, 0, 0, 0)
        XSelectInput(display, window, XEventMask.propertyChange)
        router.register(window, self)
    }

    private func atom(_ selection: Selection) -> Atom { selection == .clipboard ? atoms["CLIPBOARD"] : 1 }

    public func copy(_ text: String, to selection: Selection = .clipboard, time: Time = 0) {
        guard !text.isEmpty else { return }
        owned[selection] = text
        XSetSelectionOwner(display, atom(selection), window, time)
    }

    /// Calls `receive` later, or never when nobody has text.
    public func paste(_ selection: Selection = .clipboard, time: Time = 0, receive: @escaping (String) -> Void) {
        if let text = owned[selection] { return receive(text) }
        waiting = (selection, false, receive)
        parts = nil
        XConvertSelection(display, atom(selection), atoms["UTF8_STRING"], atoms["_DT_FORM_PASTE"], window, time)
    }

    public func handle(_ event: inout XEvent) -> Bool {
        switch event.type {
        case XEventKind.selectionClear:
            owned[event.xselectionclear.selection == 1 ? .primary : .clipboard] = nil
        case XEventKind.selectionRequest: answer(event.xselectionrequest)
        case XEventKind.selectionNotify: received(event.xselection)
        case XEventKind.propertyNotify
            where event.xproperty.atom == atoms["_DT_FORM_PASTE"] && event.xproperty.state == 0 && parts != nil:
            guard let (bytes, _) = read() else { break }
            if bytes.isEmpty || parts!.count > Self.limit { finish(parts!, isLatin1: false) } else { parts! += bytes }
        default: return false
        }
        return true
    }

    private func answer(_ request: XSelectionRequestEvent) {
        let property = request.property == 0 ? request.target : request.property
        var isDone = false
        if let text = owned[request.selection == 1 ? .primary : .clipboard] {
            let properties = XProperties(display: display, utf8String: atoms["UTF8_STRING"])
            if request.target == atoms["TARGETS"] {
                properties.writeAtoms([atoms["TARGETS"], atoms["UTF8_STRING"], XPredefinedAtom.string], to: request.requestor, property: property)
                isDone = true
            } else if request.target == atoms["UTF8_STRING"] || request.target == XPredefinedAtom.string {
                let bytes = request.target == atoms["UTF8_STRING"] ? Array(text.utf8)
                    : text.unicodeScalars.map { $0.value < 256 ? UInt8($0.value) : UInt8(ascii: "?") }
                // More than one request can carry is refused.
                if bytes.count < XMaxRequestSize(display) * 4 - 64 {
                    XChangeProperty(display, request.requestor, property, request.target, 8, 0, bytes, Int32(bytes.count))
                    isDone = true
                }
            }
        }
        var reply = XEvent()
        reply.xselection.type = XEventKind.selectionNotify
        reply.xselection.requestor = request.requestor
        reply.xselection.selection = request.selection
        reply.xselection.target = request.target
        reply.xselection.property = isDone ? property : 0
        reply.xselection.time = request.time
        XSendEvent(display, request.requestor, 0, 0, &reply)
    }

    private func received(_ event: XSelectionEvent) {
        guard let request = waiting else { return }
        guard event.property != 0, let (bytes, type) = read() else {
            // Old programs know STRING only.
            guard !request.isFallback else { return waiting = nil }
            waiting = (request.selection, true, request.receive)
            XConvertSelection(display, atom(request.selection), XPredefinedAtom.string, atoms["_DT_FORM_PASTE"], window, event.time)
            return
        }
        if type == atoms["INCR"] { parts = [] } else { finish(bytes, isLatin1: type == XPredefinedAtom.string) }
    }

    /// Reads and deletes the property.
    private func read() -> ([UInt8], Atom)? {
        var type: Atom = 0, format: Int32 = 0, count: UInt = 0, rest: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        guard XGetWindowProperty(display, window, atoms["_DT_FORM_PASTE"], 0, Self.limit / 4, 1, 0, &type, &format, &count, &rest, &data) == 0,
              type != 0 else { return nil }
        defer { if let data { XFree(data) } }
        guard format == 8, let data else { return ([], type) }
        return (Array(UnsafeBufferPointer(start: data, count: Int(count))), type)
    }

    private func finish(_ bytes: [UInt8], isLatin1: Bool) {
        let receive = waiting?.receive
        (waiting, parts) = (nil, nil)
        let text = isLatin1 ? String(String.UnicodeScalarView(bytes.map { Unicode.Scalar($0) })) : String(decoding: bytes, as: UTF8.self)
        receive?(text.replacingLineEnds())
    }
}

private extension String {
    func replacingLineEnds() -> String {
        String(flatMap { (character: Character) -> [Character] in
            character == "\r\n" || character == "\r" ? ["\n"] : character == "\0" ? [] : [character]
        })
    }
}
