// Messages as applications hold them (lib/api/c/api_message.C).

import Foundation
import ToolTalkCore

public final class TtClientMessage: TtMessage, @unchecked Sendable {
    unowned let client: ToolTalkClient
    private var callbacks: [TtMessageCallback] = []
    private var userData: [Int32: Any] = [:]

    init(client: ToolTalkClient) {
        self.client = client
        super.init()
    }

    /// `tt_message_id`.
    public var apiID: String { "\(id) \(sender?.id ?? "")" }
    public var isStartMessage: Bool { flags.contains(.isStartMessage) }
    public var isAwaitingReply: Bool { flags.contains(.awaitingReply) }

    // MARK: attributes

    /// Attribute changes go through here: another thread may be sending
    /// or merging an answer into this message.
    private func change(_ body: (TtClientMessage) throws -> Void) rethrows { try client.locked { try body(self) } }

    public func setClass(_ value: TtClass) { change { $0.messageClass = value } }
    public func setAddress(_ value: TtAddress) { change { $0.paradigm = value } }
    public func setScope(_ value: TtScope) { change { $0.scope = value; $0.guardField(.scope, true) } }
    public func setDisposition(_ value: TtDisposition) {
        change { $0.reliability = value; $0.guardField(.reliability, value != .discard) }
    }
    public func setOp(_ value: String?) { change { $0.op = value; $0.guardField(.op, !value.isEmptyTt) } }
    public func setObject(_ value: String?) { change { $0.object = value; $0.guardField(.object, !value.isEmptyTt) } }
    public func setSenderPtype(_ value: String?) {
        change { $0.senderPtype = value; $0.guardField(.senderPtype, !value.isEmptyTt) }
    }
    public func setHandler(procid: String) throws {
        guard !procid.isEmpty else { throw TtStatus.errProcid }
        change { $0.setHandler(TtProcID(id: procid)) }
    }
    public func setHandlerPtypeName(_ value: String?) { change { $0.setHandlerPtype(value) } }
    public func setStatusText(_ value: String?) { change { $0.setStatusString(value) } }

    /// A start message stays marked until a real status is given.
    public func setStatusCode(_ value: Int32) {
        change {
            if value == TtStatus.ok.rawValue, $0.status == TtStatus.wrnStartMessage.rawValue { return }
            $0.setStatus(value)
        }
    }

    /// The otype must be known to the session.
    public func setOtype(_ value: String) throws {
        try client.validateOtype(value)
        change { $0.setOtypeUnchecked(value) }
    }

    func setOtypeUnchecked(_ value: String?) { otype = value; guardField(.otype, !value.isEmptyTt) }

    /// The local form of the file name.
    public var localFile: String? { file.map { NetworkPath.local($0) } }

    public func setFile(_ path: String?) {
        let network = path.map { NetworkPath.make($0) }
        change { $0.setNetworkFile(network) }
    }

    func setNetworkFile(_ path: String?) {
        guard let path, !path.isEmpty else { return }
        file = path
        guardField(.file, true)
    }

    public func setSession(_ id: String) throws {
        let found: ClientSession
        do { found = try client.session(id: id) } catch { throw TtStatus.errSession }
        change { $0.setSession(found.ref) }
    }

    func setSession(_ ref: TtSessionRef?) { session = ref; guardField(.session, ref != nil) }

    // MARK: arguments

    public func addArg(_ mode: TtMode, _ type: String, value: TtArg.Value) {
        change { $0.args.append(TtArg(mode: mode, type: type, value: value)); $0.guardField(.args, true) }
    }

    public func addArg(_ mode: TtMode, _ type: String = "string", _ value: String?) {
        addArg(mode, type, value: .bytes(value.map { Array($0.utf8) }))
    }

    public func arg(_ index: Int) throws -> TtArg {
        try client.locked {
            guard args.indices.contains(index) else { throw TtStatus.errNum }
            return args[index]
        }
    }

    public func setArg(_ index: Int, _ value: TtArg.Value) throws {
        try change {
            guard $0.args.indices.contains(index) else { throw TtStatus.errNum }
            $0.args[index].value = value
        }
    }

    // MARK: contexts, kept in the order of their names

    public func setContext(_ slot: String, _ value: TtArg.Value) throws {
        let name = try checkedSlotName(slot), argument = contextArgument(value)
        change {
            if let known = $0.contexts.firstIndex(where: { $0.slotName == name }) {
                $0.contexts[known].value = argument
            } else {
                let place = $0.contexts.firstIndex { $0.slotName.orEmpty > name } ?? $0.contexts.endIndex
                $0.contexts.insert(TtMessageContext(slotName: name, value: argument), at: place)
                $0.guardField(.contexts, true)
            }
        }
    }

    public func contextValue(_ slot: String) throws -> TtArg {
        try client.locked {
            guard let value = context(named: slot)?.value else { throw TtStatus.errSlotName }
            return value
        }
    }

    // MARK: callbacks and user data

    public func addCallback(_ callback: @escaping TtMessageCallback) { change { $0.callbacks.append(callback) } }
    /// Latest first.
    var callbackList: [TtMessageCallback] { client.locked { callbacks.reversed() } }
    public func userData(_ key: Int32) -> Any? { client.locked { userData[key] } }
    public func setUserData(_ key: Int32, _ value: Any?) { change { $0.userData[key] = value } }

    /// The registered pattern this message arrived by.
    public var pattern: TtClientPattern? {
        client.locked { patternID.flatMap { $0.isEmpty ? nil : client.patterns[$0] } }
    }

    // MARK: protocol actions

    @discardableResult public func send() throws -> TtStatus { try client.send(self) }
    @discardableResult public func sendOnExit() throws -> TtStatus { try client.sendOnExit(self) }
    @discardableResult public func reply() throws -> TtStatus { try client.update(self, to: .handled) }
    @discardableResult public func reject() throws -> TtStatus { try client.update(self, to: .rejected) }
    @discardableResult public func fail() throws -> TtStatus { try client.update(self, to: .failed) }
    @discardableResult public func accept() throws -> TtStatus { try client.accept(self) }
    @discardableResult public func destroy() -> TtStatus { client.destroy(self) }
}

public extension ToolTalkClient {
    private func blankMessage() throws -> TtClientMessage {
        let process = try process()
        let message = TtClientMessage(client: self)
        message.id = nextMessageID()
        message.uid = UInt32(getuid())
        message.gid = UInt32(getgid())
        message.sender = process.ref
        message.guardField(.sender, true)
        return message
    }

    private func adopt(_ message: TtClientMessage) -> TtClientMessage {
        locked { messages[message.key] = message }
        return message
    }

    /// A new message with the defaults of the current procid.
    func createMessage() throws -> TtClientMessage {
        let message = try blankMessage(), process = try process()
        locked {
            message.setNetworkFile(process.defaultFile)
            message.setSession(process.session.ref)
            message.senderPtype = process.defaultPtype
            message.guardField(.senderPtype, !process.defaultPtype.isEmptyTt)
        }
        return adopt(message)
    }

    private func create(_ messageClass: TtClass, _ address: TtAddress, _ op: String) throws -> TtClientMessage {
        let message = try createMessage()
        message.setAddress(address)
        message.setClass(messageClass)
        message.setOp(op)
        return message
    }

    /// `tt_pnotice_create` and `tt_prequest_create`.
    func createMessage(_ messageClass: TtClass, scope: TtScope, op: String) throws -> TtClientMessage {
        let message = try create(messageClass, .procedure, op)
        message.setScope(scope)
        return message
    }

    /// `tt_onotice_create` and `tt_orequest_create`.
    func createMessage(_ messageClass: TtClass, object: String, op: String) throws -> TtClientMessage {
        let message = try create(messageClass, .object, op)
        message.setObject(object)
        return message
    }

    /// The same request for the otype's parent (`tt_message_create_super`).
    func createSuper(of original: TtClientMessage) throws -> TtClientMessage {
        guard original.paradigm == .object || original.paradigm == .otype else { throw TtStatus.errAddress }
        if original.paradigm == .object, original.object.isEmptyTt { throw TtStatus.errObjid }
        if original.otype.isEmptyTt { throw TtStatus.errOtype }
        let message = try blankMessage()
        locked {
            message.messageClass = original.messageClass
            message.paradigm = original.paradigm
            message.op = original.op
            message.guardField(.op, !original.op.isEmptyTt)
            if original.paradigm == .object {
                message.object = original.object
                message.guardField(.object, true)
            }
            message.setOtypeUnchecked(original.otype)
            message.args = original.args
            message.guardField(.args, !original.args.isEmpty)
            message.flags.insert(.isSuper)
        }
        return adopt(message)
    }

    /// Forgets the message. One that still waits for an answer only gives
    /// `.wrnStopped` and stays.
    @discardableResult
    func destroy(_ message: TtClientMessage) -> TtStatus {
        if message.messageClass == .offer { _ = try? update(message, to: .abstained) }
        return locked {
            if message.isAwaitingReply { return .wrnStopped }
            switch message.messageClass {
            case .request where ![.rejected, .handled, .failed].contains(message.state): return .wrnStopped
            case .offer where ![.returned, .rejected, .accepted, .abstained].contains(message.state): return .wrnStopped
            default: break
            }
            if messages[message.key] === message { messages[message.key] = nil }
            return .ok
        }
    }
}
