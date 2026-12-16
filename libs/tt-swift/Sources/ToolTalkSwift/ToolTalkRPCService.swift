import Foundation

/// Stateful session dispatcher for the legacy ToolTalk RPC endpoint.
/// Wire-level nested message/pattern XDR is kept opaque until decoded by the
/// versioned object codecs; session and process bookkeeping is performed here.
public final class ToolTalkRPCService {
    private struct ProcessState {
        var files: Set<String> = []
        var contexts: Set<String> = []
        var patterns: [String: Data] = [:]
        var ptypes: Set<String> = []
        var fd: Int32?
        var active = true
        var lastHeartbeat = Date()
    }

    public let sessionID: String
    private let lock = NSRecursiveLock()
    private var processes: [String: ProcessState] = [:]
    private var sessionProperties: [String: [String]] = [:]
    private var propertyOrder: [String] = []
    private let keyAllocator = ToolTalkProcessKeyAllocator()

    public init(sessionID: String) { self.sessionID = sessionID }

    public func dispatch(_ procedure: ToolTalkRPCProcedure,
                         _ arguments: ToolTalkRPCArguments) throws -> ToolTalkRPCValueResult {
        lock.lock(); defer { lock.unlock() }
        switch (procedure, arguments) {
        case (.null, .empty):
            return ToolTalkRPCValueResult(status: 0)
        case (.verifySession, .empty):
            return ToolTalkRPCValueResult(status: 0, stringValue: sessionID)
        case (.allocateProcIDKey, .empty):
            return ToolTalkRPCValueResult(status: 0, stringValue: keyAllocator.next())
        case (.joinSession, .procID(let proc)):
            withState(for: proc) { $0.active = true }
            return ToolTalkRPCValueResult(status: 0, integerValue: 0)
        case (.quitSession, .procID(let proc)):
            withState(for: proc) { $0.active = false }
            return success
        case (.closeProcID, .procID(let proc)):
            processes.removeValue(forKey: proc.identifier)
            return ToolTalkRPCValueResult(status: 0, integerValue: 0)
        case (.joinFile, .file(let proc, let path)):
            guard let path else { return failure }
            withState(for: proc) { $0.files.insert(path) }
            return success
        case (.quitFile, .file(let proc, let path)):
            if let path { withState(for: proc) { $0.files.remove(path) } }
            return success
        case (.setFDChannel, .fdChannel(let channel)):
            withState(for: channel.procID) { $0.fd = channel.port }
            return status(TT.unimplemented)
        case (.joinContext, .context(let proc, let bytes)):
            withState(for: proc) { $0.contexts.insert(bytes.base64EncodedString()) }
            return status(TT.unimplemented)
        case (.quitContext, .context(let proc, let bytes)):
            withState(for: proc) { $0.contexts.remove(bytes.base64EncodedString()) }
            return status(TT.unimplemented)
        case (.addPattern, .procIDAndObject), (.addPatternWithContext, .procIDAndObject):
            return status(TT.unimplemented)
        case (.deletePattern, .procIDAndString(let proc, let id)):
            if let id { withState(for: proc) { $0.patterns.removeValue(forKey: id) } }
            return status(TT.unimplemented)
        case (.declarePType, .procIDAndString(let proc, let ptype)):
            if let ptype { withState(for: proc) { $0.ptypes.insert(ptype) } }
            return success
        case (.undeclarePType, .procIDAndString(let proc, let ptype)):
            if let ptype { withState(for: proc) { $0.ptypes.remove(ptype) } }
            return success
        case (.existsPType, .procIDAndString(let proc, let ptype)):
            let exists = ptype.map { name in processes[proc.identifier]?.ptypes.contains(name) ?? false } ?? false
            return status(exists ? TT.ok : TT.badPType)
        case (.unblockPType, .procIDAndString(_, _)):
            return status(TT.unimplemented)
        case (.setProperty, .property(let name, let value, _)),
             (.addProperty, .property(let name, let value, _)):
            guard let name, let value else { return failure }
            if sessionProperties[name] == nil { propertyOrder.append(name) }
            if procedure == .setProperty { sessionProperties[name] = [value] }
            else { sessionProperties[name, default: []].append(value) }
            return success
        case (.getProperty, .property(let name, _, let index)):
            let values = name.flatMap { sessionProperties[$0] } ?? []
            guard index >= 0, Int(index) < values.count else {
                let propertyExists = name.map { sessionProperties[$0] != nil } ?? false
                return ToolTalkRPCValueResult(status: propertyExists ? TT.badNumber : TT.badPropertyName,
                                              stringValue: "", integerValue: 0)
            }
            return ToolTalkRPCValueResult(status: 0, stringValue: values[Int(index)])
        case (.propertyCount, .property(let name, _, _)):
            let count = name.flatMap { sessionProperties[$0]?.count } ?? 0
            let exists = name.map { sessionProperties[$0] != nil } ?? false
            return ToolTalkRPCValueResult(status: exists ? TT.ok : TT.badPropertyName,
                                          stringValue: "", integerValue: Int32(clamping: count))
        case (.propertyNamesCount, .property(_, _, _)):
            return ToolTalkRPCValueResult(status: 0, stringValue: "", integerValue: Int32(clamping: propertyOrder.count))
        case (.propertyName, .property(_, _, let index)):
            guard index >= 0, Int(index) < propertyOrder.count else {
                return ToolTalkRPCValueResult(status: TT.badNumber, stringValue: "", integerValue: 0)
            }
            return ToolTalkRPCValueResult(status: 0, stringValue: propertyOrder[Int(index)])
        case (.loadTypes, .types(_)):
            return status(TT.unimplemented)
        case (.updateMessage, .update(_, _)):
            return status(TT.unimplemented)
        case (.updateMessageV2, .update(_, _)), (.handlerUpdateMessage, .update(_, _)):
            return success
        case (.dispatch, .object(_)), (.dispatchWithContext, .object(_)), (.dispatchOnExit, .object(_)):
            return status(TT.unimplemented)
        case (.dispatchV2, .object(_)), (.dispatchV2WithContext, .object(_)), (.handlerDispatch, .object(_)):
            return success
        case (.nextMessage, .procID(_)):
            var xdr = ToolTalkXDRWriter(); xdr.writeInt32(0)
            return ToolTalkRPCValueResult(status: 0, integerValue: 1, opaqueValue: xdr.data)
        case (.messageReadV2, .procID(_)):
            return ToolTalkRPCValueResult(status: 0)
        case (.otypeDerivedCount, .otype), (.otypeDerived, .otype), (.otypeBase, .otype),
             (.otypeIsDerived, .otype), (.otypeObserveCount, .otype), (.otypeHandleCount, .otype),
             (.otypeObserveOperation, .otype), (.otypeHandleOperation, .otype),
             (.otypeObserveArgumentCount, .otype), (.otypeHandleArgumentCount, .otype),
             (.otypeObserveArgumentMode, .otype), (.otypeHandleArgumentMode, .otype),
             (.otypeObserveArgumentType, .otype), (.otypeHandleArgumentType, .otype):
            return ToolTalkRPCValueResult(status: TT.badOType, stringValue: "", integerValue: 0)
        default:
            throw ToolTalkXDRFailure.invalidValue("RPC argument schema does not match procedure \(procedure.rawValue)")
        }
    }

    private var success: ToolTalkRPCValueResult { ToolTalkRPCValueResult(status: 0, integerValue: 0) }
    private var failure: ToolTalkRPCValueResult { status(TT.invalid) }

    private func status(_ value: Int32) -> ToolTalkRPCValueResult {
        ToolTalkRPCValueResult(status: value, integerValue: value)
    }

    private enum TT {
        static let ok: Int32 = 0
        static let invalid: Int32 = 1029
        static let badNumber: Int32 = 1035
        static let badOType: Int32 = 1038
        static let badPropertyName: Int32 = 1044
        static let badPType: Int32 = 1045
        static let unimplemented: Int32 = 1054
    }

    private func withState<T>(for proc: ToolTalkProcID, _ update: (inout ProcessState) -> T) -> T {
        if var existing = processes[proc.identifier] {
            existing.lastHeartbeat = Date()
            let result = update(&existing)
            processes[proc.identifier] = existing
            return result
        }
        var fresh = ProcessState()
        fresh.lastHeartbeat = Date()
        let result = update(&fresh)
        processes[proc.identifier] = fresh
        return result
    }
}
