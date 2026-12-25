import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation

/// X11 selection transport used by the Motif WSM binary protocol.
/// The request bytes are stored on the requestor window in the conversion
/// property before XConvertSelection; the selection owner replaces them with
/// the reply bytes, matching the parameterized selection transfer used by
/// Motif's UTM layer.
final class WsmSelectionTransport {
    enum Failure: Error {
        case internalError
        case conversionFailed
        case noSelectionOwner
        case timedOut
        case noConfigFormat
        case configFormatAlreadySet

        var legacyCode: WSMProtocol.ErrorCode {
            switch self {
            case .internalError: return .internalError
            case .conversionFailed: return .conversionFailed
            case .noSelectionOwner: return .noSelectionOwner
            case .timedOut: return .timeout
            case .noConfigFormat: return .noConfigFormat
            case .configFormatAlreadySet: return .configFormatAlreadySet
            }
        }
    }

    private struct Pending {
        let selection: Atom
        let target: Atom
        let time: Time
        let request: WSMProtocol.Request
        let client: WSMProtocol.ClientType
        let formats: WSMProtocol.ConfigFormats
        let deadline: Date
        let completion: (Result<WSMProtocol.Reply, Failure>) -> Void
    }

    private let display: OpaquePointer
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
    private let propertyPrefix: String
    private var nextPropertyID: UInt32 = 1
    private var pending: [Atom: Pending] = [:]
    var hasPendingRequests: Bool { !pending.isEmpty }
    private var selectionTimestamps: [Atom: Time] = [:]
    private var formatsByClient: [Window: WSMProtocol.ConfigFormats] = [:]
    private var protocolSessions: [WSMProtocol.ClientType: WSMProtocol.Session] = [:]
    private var lastRequestTimestamp: Time = 0
    private var requestTimestampIncrement: Time = 0
    private var isClosed = false

    init(display: OpaquePointer, screen: Int32, root: Window) {
        self.display = display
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
        propertyPrefix = "_DTWM_SWIFT_WSM_\(getpid())"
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

    var windowManagerSelection: Atom { selections[.windowManager] ?? 0 }
    var workspaceManagerSelection: Atom { selections[.workspaceManager] ?? 0 }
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
        let abandoned = Array(pending)
        pending.removeAll()
        for (property, item) in abandoned {
            XDeleteProperty(display, requestor, property)
            item.completion(.failure(.noSelectionOwner))
        }
        for selection in selections.values where XGetSelectionOwner(display, selection) == root {
            XSetSelectionOwner(display, selection, 0, 0)
        }
        formatsByClient.removeAll()
        protocolSessions.removeAll()
    }

    func selectionLost(_ selection: Atom) {
        guard let client = selections.first(where: { $0.value == selection })?.key else { return }
        protocolSessions.removeValue(forKey: client)
        formatsByClient.removeAll()
        let abandoned = pending.filter { $0.value.selection == selection }
        for (property, item) in abandoned {
            pending.removeValue(forKey: property)
            XDeleteProperty(display, requestor, property)
            item.completion(.failure(.noSelectionOwner))
        }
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
            success = write(atoms: targets(for: additionalTargets), to: event.requestor, property: property)
        } else if event.target == timestamp {
            success = write(words: [selectionTimestamps[event.selection] ?? event.time],
                            type: integer, to: event.requestor, property: property)
        } else if event.target == multiple {
            success = handleMultiple(event, formats: formats, additionalTargets: additionalTargets,
                                    dispatch: dispatch, convertAdditional: convertAdditional)
        } else if let type = protocolAtoms.first(where: { $0.value == event.target })?.key {
            success = convert(type: type, event: event, property: property,
                              formats: formats, dispatch: dispatch)
        } else {
            success = convertAdditional(event)
        }
        sendNotify(event, property: success ? property : 0)
        return true
    }

    @discardableResult
    func handle(_ event: XSelectionEvent) -> Bool {
        guard event.requestor == requestor else { return false }
        let property = event.property == 0
            ? pending.first(where: {
                $0.value.selection == event.selection && $0.value.target == event.target
                    && $0.value.time == event.time
            })?.key
            : event.property
        guard let property, let pendingRequest = pending.removeValue(forKey: property) else { return false }
        defer { if event.property != 0 { XDeleteProperty(display, requestor, property) } }
        guard event.selection == pendingRequest.selection,
              event.target == pendingRequest.target else {
            pendingRequest.completion(.failure(.internalError))
            return true
        }
        guard event.property != 0 else {
            pendingRequest.completion(.failure(
                XGetSelectionOwner(display, event.selection) == 0 ? .noSelectionOwner : .conversionFailed
            ))
            return true
        }
        guard let (type, format, bytes) = readByteProperty(requestor, property),
              type == pendingRequest.target, format == WSMProtocol.format,
              let reply = try? WSMProtocol.decodeReply(
                Data(bytes), for: pendingRequest.request, formats: pendingRequest.formats
              ) else {
            pendingRequest.completion(.failure(.internalError))
            return true
        }
        var session = protocolSessions[pendingRequest.client] ?? WSMProtocol.Session()
        session.accept(reply)
        protocolSessions[pendingRequest.client] = session
        pendingRequest.completion(.success(reply))
        return true
    }

    func request(_ request: WSMProtocol.Request, to client: WSMProtocol.ClientType,
                 time: Time, timeout: TimeInterval = 10,
                 completion: @escaping (Result<WSMProtocol.Reply, Failure>) -> Void) throws {
        guard let selection = selections[client], XGetSelectionOwner(display, selection) != 0 else {
            completion(.failure(.noSelectionOwner))
            throw Failure.noSelectionOwner
        }
        var session = protocolSessions[client] ?? WSMProtocol.Session()
        let payload: Data
        do {
            payload = try session.encode(request)
        } catch let error as WSMProtocol.CodecError {
            let failure: Failure
            switch error.legacyErrorCode {
            case .noConfigFormat: failure = .noConfigFormat
            case .configFormatAlreadySet: failure = .configFormatAlreadySet
            default: failure = .conversionFailed
            }
            completion(.failure(failure))
            throw failure
        }
        let formats = session.formats
        protocolSessions[client] = session
        let requestTime = nextRequestTimestamp(after: time)
        let propertyName = "\(propertyPrefix)_\(nextPropertyID)"
        nextPropertyID &+= 1
        let property = propertyName.withCString { XInternAtom(display, $0, 0) }
        guard let target = protocolAtoms[request.type] else {
            completion(.failure(.conversionFailed))
            throw Failure.conversionFailed
        }
        let wrote = payload.withUnsafeBytes { bytes in
            XChangeProperty(display, requestor, property, selection, WSMProtocol.format, 0,
                            bytes.baseAddress?.assumingMemoryBound(to: UInt8.self), Int32(payload.count))
        }
        guard wrote != 0 else { completion(.failure(.conversionFailed)); throw Failure.conversionFailed }
        pending[property] = Pending(selection: selection, target: target, time: requestTime,
                                     request: request, client: client,
                                     formats: formats, deadline: Date().addingTimeInterval(timeout),
                                     completion: completion)
        XConvertSelection(display, selection, target, property, requestor, requestTime)
        XFlush(display)
    }

    private func nextRequestTimestamp(after proposed: Time) -> Time {
        var value = proposed == 0 ? serverTime() : proposed
        if value == lastRequestTimestamp {
            requestTimestampIncrement &+= 1
            value &+= max(requestTimestampIncrement, 1)
        } else {
            requestTimestampIncrement = 0
        }
        lastRequestTimestamp = value
        return value
    }

    func expireRequests(now: Date = Date()) {
        let expired = pending.filter { $0.value.deadline <= now }
        for (property, item) in expired {
            pending.removeValue(forKey: property)
            XDeleteProperty(display, requestor, property)
            item.completion(.failure(.timedOut))
        }
    }

    private func convert(type: WSMProtocol.MessageType, event: XSelectionRequestEvent,
                         property: Atom, formats: WSMProtocol.ConfigFormats,
                         dispatch: (WSMProtocol.Request) -> WSMProtocol.Reply?) -> Bool {
        let negotiatedFormats = formatsByClient[event.requestor] ?? formats
        guard let (inputType, inputFormat, bytes) = readByteProperty(event.requestor, property),
              inputType == event.selection,
              inputFormat == WSMProtocol.format,
              let request = try? WSMProtocol.decodeRequest(Data(bytes), type: type, formats: negotiatedFormats),
              let reply = dispatch(request),
              reply.type == request.type,
              let output = try? WSMProtocol.encode(reply, for: request, formats: negotiatedFormats) else {
            return false
        }
        if case .extensions = request { formatsByClient[event.requestor] = WSMProtocol.ConfigFormats() }
        if case .configFormat(let config) = reply { formatsByClient[event.requestor] = config }
        return write(bytes: Array(output), type: event.target, format: WSMProtocol.format,
                     to: event.requestor, property: property)
    }

    private func handleMultiple(_ event: XSelectionRequestEvent,
                                formats: WSMProtocol.ConfigFormats,
                                additionalTargets: [Atom],
                                dispatch: (WSMProtocol.Request) -> WSMProtocol.Reply?,
                                convertAdditional: (XSelectionRequestEvent) -> Bool) -> Bool {
        let property = event.property == 0 ? event.target : event.property
        guard let (type, words) = readLongProperty(event.requestor, property),
              type == atomPair, words.count % 2 == 0 else { return false }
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
                ok = write(atoms: targets(for: additionalTargets), to: event.requestor, property: destination)
            } else if target == timestamp {
                ok = write(words: [selectionTimestamps[event.selection] ?? event.time],
                           type: integer, to: event.requestor, property: destination)
            } else if let message = protocolAtoms.first(where: { $0.value == target })?.key {
                ok = convert(type: message, event: nested, property: destination,
                             formats: formats, dispatch: dispatch)
            } else {
                ok = convertAdditional(nested)
            }
            pairs.append((target, ok ? destination : 0))
        }
        var output: [UInt32] = []
        for (target, destination) in pairs { output += [UInt32(target), UInt32(destination)] }
        return write(longs: output, type: atomPair, to: event.requestor, property: property)
    }

    private func readByteProperty(_ window: Window, _ property: Atom) -> (Atom, Int32, [UInt8])? {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var pointer: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(display, window, property, 0, 1 << 20, 0, 0,
                                        &type, &format, &count, &remaining, &pointer)
        defer { if let pointer { XFree(pointer) } }
        guard status == 0, remaining == 0, format == 8 else { return nil }
        guard count > 0 else { return (type, format, []) }
        guard let pointer else { return nil }
        return (type, format, Array(UnsafeBufferPointer(start: pointer, count: Int(count))))
    }

    private func readLongProperty(_ window: Window, _ property: Atom) -> (Atom, [UInt32])? {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var pointer: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(display, window, property, 0, 1 << 20, 0, 0,
                                        &type, &format, &count, &remaining, &pointer)
        defer { if let pointer { XFree(pointer) } }
        guard status == 0, remaining == 0, format == 32, let pointer else { return nil }
        let longs = UnsafeRawPointer(pointer).assumingMemoryBound(to: CLong.self)
        return (type, (0..<Int(count)).map { UInt32(truncatingIfNeeded: longs[$0]) })
    }

    private func write(bytes: [UInt8], type: Atom, format: Int32,
                       to window: Window, property: Atom) -> Bool {
        let result = bytes.withUnsafeBufferPointer {
            XChangeProperty(display, window, property, type, format, 0, $0.baseAddress,
                            Int32(format == 32 ? bytes.count / 4 : bytes.count))
        }
        return result != 0
    }

    private func write(atoms: [Atom], to window: Window, property: Atom) -> Bool {
        write(longs: atoms.map { UInt32($0) }, type: Atom(4), to: window, property: property)
    }

    private func write(words: [Time], type: Atom, to window: Window, property: Atom) -> Bool {
        write(longs: words.map { UInt32(truncatingIfNeeded: $0) }, type: type,
              to: window, property: property)
    }

    private func write(longs: [UInt32], type: Atom, to window: Window, property: Atom) -> Bool {
        let nativeLongs = longs.map { CLong($0) }
        let result = nativeLongs.withUnsafeBufferPointer {
            XChangeProperty(display, window, property, type, 32, 0,
                            $0.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self) },
                            Int32(nativeLongs.count))
        }
        return result != 0
    }

    private func sendNotify(_ request: XSelectionRequestEvent, property: Atom) {
        var event = XEvent()
        event.xselection.type = 31
        event.xselection.display = display
        event.xselection.requestor = request.requestor
        event.xselection.selection = request.selection
        event.xselection.target = request.target
        event.xselection.property = property
        event.xselection.time = request.time
        XSendEvent(display, request.requestor, 0, 0, &event)
        XFlush(display)
    }

    private func serverTime() -> Time {
        let marker = [UInt8(0)]
        _ = marker.withUnsafeBufferPointer {
            XChangeProperty(display, requestor, timeProperty, integer, 8, 0,
                            $0.baseAddress, Int32($0.count))
        }
        var event = XEvent()
        _ = XWindowEvent(display, requestor, Int(1 << 22), &event)
        return event.xproperty.time
    }

}
