import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation

/// X11 selection transport used by the Motif WSM binary protocol.
/// A client stores the request bytes on its own window in the conversion
/// property before XConvertSelection; the owner of the selection, this window
/// manager, replaces them with the reply bytes.
final class WsmSelectionTransport {
    private let display: OpaquePointer
    private let props: XProperties
    private let root: Window
    private let targets: Atom
    private let multiple: Atom
    private let timestamp: Atom
    private let atomPair: Atom
    private let integer: Atom
    private let timeProperty: Atom
    private let protocolAtoms: [WSMProtocol.MessageType: Atom]
    private let selections: [WSMProtocol.ClientType: Atom]
    private let requestor: Window
    private var selectionTimestamps: [Atom: Time] = [:]
    private var formatsByClient: [Window: WSMProtocol.ConfigFormats] = [:]
    private var isClosed = false

    init(display: OpaquePointer, screen: Int32, root: Window, props: XProperties) {
        self.display = display
        self.props = props
        self.root = root
        targets = XInternAtom(display, "TARGETS", 0)
        multiple = XInternAtom(display, "MULTIPLE", 0)
        timestamp = XInternAtom(display, "TIMESTAMP", 0)
        atomPair = XInternAtom(display, "ATOM_PAIR", 0)
        integer = XInternAtom(display, "INTEGER", 0)
        timeProperty = XInternAtom(display, "_DTWM_SWIFT_WSM_SERVER_TIME", 0)
        protocolAtoms = Dictionary(uniqueKeysWithValues: WSMProtocol.MessageType.allCases.map {
            ($0, XInternAtom(display, $0.targetName, 0))
        })
        selections = Dictionary(uniqueKeysWithValues: [
            WSMProtocol.ClientType.windowManager,
            WSMProtocol.ClientType.workspaceManager,
        ].compactMap { client in
            guard let name = try? WSMProtocol.selectionName(screen: Int(screen), client: client) else {
                return nil
            }
            return (client, XInternAtom(display, name, 0))
        })
        requestor = XCreateSimpleWindow(display, root, -1, -1, 1, 1, 0, 0, 0)
        _ = XSelectInput(display, requestor, Int(1 << 22))
    }

    deinit {
        close()
    }

    /// Releases X resources while the shared Display is still open.
    /// WindowManager owns the display and must call this before XCloseDisplay.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        releaseAll()
        XDestroyWindow(display, requestor)
    }

    var supportedTargets: [Atom] {
        [targets, multiple, timestamp] + WSMProtocol.MessageType.allCases.compactMap { protocolAtoms[$0] }
    }

    func targets(for additional: [Atom]) -> [Atom] { supportedTargets + additional }

    @discardableResult
    func claim(_ client: WSMProtocol.ClientType, timestamp: Time) -> Bool {
        guard let selection = selections[client], XGetSelectionOwner(display, selection) == 0 else {
            return false
        }
        let ownershipTime = timestamp == 0 ? serverTime() : timestamp
        XSetSelectionOwner(display, selection, root, ownershipTime)
        guard XGetSelectionOwner(display, selection) == root else { return false }
        selectionTimestamps[selection] = ownershipTime
        return true
    }

    func releaseAll() {
        for selection in selections.values where XGetSelectionOwner(display, selection) == root {
            XSetSelectionOwner(display, selection, 0, 0)
        }
        formatsByClient.removeAll()
    }

    func selectionLost(_ selection: Atom) {
        guard selections.values.contains(selection) else { return }
        formatsByClient.removeAll()
    }

    func requestorDestroyed(_ window: Window) {
        formatsByClient.removeValue(forKey: window)
    }

    /// Handle an event only when its selection belongs to this transport.
    @discardableResult
    func handle(_ event: XSelectionRequestEvent, formats: WSMProtocol.ConfigFormats,
                additionalTargets: [Atom] = [],
                dispatch: (WSMProtocol.Request) -> WSMProtocol.Reply?,
                convertAdditional: (XSelectionRequestEvent) -> Bool = { _ in false }) -> Bool {
        guard selections.values.contains(event.selection),
              XGetSelectionOwner(display, event.selection) == root else { return false }
        let property = event.property == 0 ? event.target : event.property
        var success = false
        if event.target == targets {
            success = props.writeAtoms(targets(for: additionalTargets), to: event.requestor, property: property)
        } else if event.target == timestamp {
            success = writeTimestamp(of: event, to: property)
        } else if event.target == multiple {
            success = handleMultiple(event, formats: formats, additionalTargets: additionalTargets,
                                    dispatch: dispatch, convertAdditional: convertAdditional)
        } else if let type = protocolAtoms.first(where: { $0.value == event.target })?.key {
            success = convert(type: type, event: event, property: property,
                              formats: formats, dispatch: dispatch)
        } else {
            success = convertAdditional(event)
        }
        props.sendSelectionNotify(to: event, property: success ? property : 0)
        XFlush(display)
        return true
    }

    private func convert(type: WSMProtocol.MessageType, event: XSelectionRequestEvent,
                         property: Atom, formats: WSMProtocol.ConfigFormats,
                         dispatch: (WSMProtocol.Request) -> WSMProtocol.Reply?) -> Bool {
        let negotiatedFormats = formatsByClient[event.requestor] ?? formats
        guard let (inputType, bytes) = readMessage(event.requestor, property), inputType == event.selection,
              let request = try? WSMProtocol.decodeRequest(Data(bytes), type: type, formats: negotiatedFormats),
              let reply = dispatch(request),
              reply.type == request.type,
              let output = try? WSMProtocol.encode(reply, for: request, formats: negotiatedFormats) else {
            return false
        }
        if case .extensions = request { formatsByClient[event.requestor] = WSMProtocol.ConfigFormats() }
        if case .configFormat(let config) = reply { formatsByClient[event.requestor] = config }
        return props.writeBytes(Array(output), to: event.requestor, property: property, type: event.target)
    }

    private func handleMultiple(_ event: XSelectionRequestEvent,
                                formats: WSMProtocol.ConfigFormats,
                                additionalTargets: [Atom],
                                dispatch: (WSMProtocol.Request) -> WSMProtocol.Reply?,
                                convertAdditional: (XSelectionRequestEvent) -> Bool) -> Bool {
        let property = event.property == 0 ? event.target : event.property
        guard let value = props.read(from: event.requestor, property: property, limit: 1 << 20),
              value.isComplete, value.type == atomPair, let words = value.words, words.count % 2 == 0 else { return false }
        var pairs: [(Atom, Atom)] = []
        for offset in stride(from: 0, to: words.count, by: 2) {
            let target = Atom(words[offset])
            let destination = Atom(words[offset + 1])
            if destination == 0 || destination == property {
                pairs.append((target, 0))
                continue
            }
            var nested = event
            nested.target = target
            nested.property = destination
            let ok: Bool
            if target == targets {
                ok = props.writeAtoms(targets(for: additionalTargets), to: event.requestor, property: destination)
            } else if target == timestamp {
                ok = writeTimestamp(of: event, to: destination)
            } else if let message = protocolAtoms.first(where: { $0.value == target })?.key {
                ok = convert(type: message, event: nested, property: destination,
                             formats: formats, dispatch: dispatch)
            } else {
                ok = convertAdditional(nested)
            }
            pairs.append((target, ok ? destination : 0))
        }
        return props.writeLongs(pairs.flatMap { [Int($0.0), Int($0.1)] }, to: event.requestor, property: property, type: atomPair)
    }

    private func readMessage(_ window: Window, _ property: Atom) -> (type: Atom, bytes: [UInt8])? {
        guard let value = props.read(from: window, property: property, limit: 1 << 20),
              value.isComplete, let bytes = value.bytes else { return nil }
        return (value.type, bytes)
    }

    private func writeTimestamp(of event: XSelectionRequestEvent, to property: Atom) -> Bool {
        let time = selectionTimestamps[event.selection] ?? event.time
        return props.writeLongs([Int(UInt32(truncatingIfNeeded: time))], to: event.requestor, property: property,
                                type: integer)
    }

    private func serverTime() -> Time {
        props.writeBytes([0], to: requestor, property: timeProperty, type: integer)
        var event = XEvent()
        _ = XWindowEvent(display, requestor, Int(1 << 22), &event)
        return event.xproperty.time
    }
}
