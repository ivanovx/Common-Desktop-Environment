// Sending, answering and receiving (lib/mp/mp_c_message.C, mp_c_procid.C).

import Foundation
import ToolTalkCore

extension ToolTalkClient {
    private typealias Encoder = (inout XDRWriter) -> Void

    /// Takes a snapshot, so that the encoding needs no lock. Call locked.
    private func encoder(_ message: TtMessage, guards: TtMessageFields? = nil, updateMode: Bool = false) -> Encoder {
        let copy = TtMessage(copying: message)
        copy.abstainers = message.abstainers
        copy.accepters = message.accepters
        copy.rejecters = message.rejecters
        return { w in
            w.pointer(copy) { $1.encode(to: &$0, guards: guards ?? $1.fullGuards, updateMode: updateMode) }
        }
    }

    private struct DispatchReply { var status: TtStatus; var info: TtQueuedMessageInfo? }

    private func dispatch(_ message: TtMessage, on session: ClientSession) throws -> DispatchReply {
        let body = locked { encoder(message) }
        return try session.call(message.contexts.isEmpty ? .dispatch : .dispatchWithContext, body) { r in
            DispatchReply(status: try r.enum(), info: try r.pointer { try TtQueuedMessageInfo.decode(from: &$0) })
        }
    }

    // MARK: - send

    @discardableResult
    public func send(_ message: TtClientMessage) throws -> TtStatus {
        let (_, session) = try committed()
        locked { if message.session == nil { message.setSession(session.ref) } }
        if ClientTrace.shared.isOn { ClientTrace.shared.record("tt_message_send", message) }
        return try dispatch(message, observersOnly: false)
    }

    /// `_Tt_c_message::dispatch`.
    @discardableResult
    func dispatch(_ message: TtClientMessage, observersOnly: Bool) throws -> TtStatus {
        let (_, session) = try committed()
        let classes: [TtClass] = [.notice, .request, .offer]
        guard classes.contains(message.messageClass) else { throw TtStatus.errClass }
        guard message.state == .created || message.state == .queued else { throw TtStatus.errState }
        var outcome = TtStatus.ok
        switch message.paradigm {
        case .handler, .procedure:
            if message.paradigm == .handler, message.handler == nil { throw TtStatus.errProcid }
            if message.scope == .none { throw TtStatus.errScope }
        case .object:
            if message.object.isEmptyTt { throw TtStatus.errObjid }
            outcome = try resolve(message)
        case .otype:
            if message.otype.isEmptyTt { throw TtStatus.errOtype }
        default: throw TtStatus.errAddress
        }
        if message.messageClass == .offer, message.paradigm != .procedure { throw TtStatus.errAddress }

        let file = message.file.orEmpty
        let inFileScope = message.scope == .file || message.scope == .both
        if !file.isEmpty, inFileScope || message.paradigm == .otype || message.paradigm == .object {
            let interested = try onDatabase(of: file) { db -> [String] in
                try db.ensureFile(file)
                return try db.sessions(of: file)
            }
            locked { message.rsessions = interested; message.guardField(.rsessions, !interested.isEmpty) }
            if !interested.isEmpty, message.paradigm != .handler, inFileScope {
                locked { _ = message.flags.insert(.observersOnly) }
                notify(interested, of: message, on: file)
            }
        }
        if !observersOnly { locked { _ = message.flags.remove(.observersOnly) } }

        // The server takes an omitted session to be its own.
        locked { message.guardField(.session, inFileScope) }
        var status = TtStatus.ok, info: TtQueuedMessageInfo?
        var failure: Error?
        do {
            if message.scope == .session || message.scope == .fileInSession || message.state == .queued {
                let body = locked { encoder(message) }
                try session.send(oneWay: message.contexts.isEmpty ? .dispatch2 : .dispatch2WithContext, body)
            } else {
                let reply = try dispatch(message, on: session)
                status = reply.status
                info = reply.info
            }
        } catch { failure = error }
        locked {
            // An answer may have been received by another thread already.
            guard message.state == .created || message.state == .queued else { return }
            message.state = .sent
            if message.messageClass == .request || message.messageClass == .offer {
                message.flags.insert(.awaitingReply)
            }
        }
        if let info { queue(message, for: info.ptypes.compactMap { $0 }, on: file) }
        if let failure { throw failure }
        // errFile: our session is not interested in the file; no harm done.
        if status != .errFile { try status.orThrow() }
        return outcome
    }

    /// Gives every other session interested in the file its copy.
    private func notify(_ interested: [String], of message: TtClientMessage, on file: String) {
        for id in interested where !(message.session?.has(id: id) ?? false) {
            var isStale = false
            do {
                let reply = try dispatch(message, on: try session(id: id))
                isStale = reply.status == .errFile
            } catch TtStatus.errNoMP { isStale = true } catch {}
            guard isStale else { continue }
            locked { message.rsessions?.removeAll { $0 == id } }
            try? onDatabase(of: file) { try $0.deleteSession(id, from: file) }
        }
    }

    /// Keeps the message with the file for ptypes that are not running.
    private func queue(_ message: TtClientMessage, for ptypes: [String], on file: String) {
        let bytes = locked { QueuedMessage.encode(message) }
        try? onDatabase(of: file) { try $0.queue(bytes, for: ptypes, on: file) }
    }

    /// Finds type and file of the addressed object.
    private func resolve(_ message: TtClientMessage) throws -> TtStatus {
        guard message.otype.isEmptyTt else { return .ok }
        guard let spec = try? spec(message.object.orEmpty), let type = try? spec.type() else { throw TtStatus.errObjid }
        let file = try? spec.networkFile()
        locked {
            if spec.lookupStatus == .wrnStaleObjid { message.object = spec.id }
            message.setOtypeUnchecked(type)
            message.file = file
            message.guardField(.file, !file.isEmptyTt)
        }
        return spec.lookupStatus
    }

    @discardableResult
    public func sendOnExit(_ message: TtClientMessage) throws -> TtStatus {
        _ = try process()
        guard message.paradigm == .handler || message.paradigm == .procedure else { throw TtStatus.errAddress }
        guard message.state == .created else { throw TtStatus.errState }
        guard message.scope == .session else { throw TtStatus.errScope }
        let (_, session) = try committed()
        let body = locked { () -> Encoder in
            if message.session == nil { message.setSession(session.ref) }
            return encoder(message)
        }
        let status: TtStatus = try session.call(.dispatchOnExit, body) { try $0.enum() }
        try status.orThrow()
        locked { message.state = .sent }
        return .ok
    }

    // MARK: - answers

    /// The fields an answer carries (`set_return_handler_flags`).
    private func answerGuards(_ m: TtClientMessage) -> TtMessageFields {
        var optional: TtMessageFields = [.handler, .statusString, .file, .object, .contexts, .offerees, .opnum]
        if m.isStartMessage { optional.insert(.handlerPtype) }
        if m.scope != .session { optional.insert(.scope) }
        var guards: TtMessageFields = [.id, .messageClass, .sender, .status, .flags]
        guards.formUnion(m.fullGuards.intersection(optional))
        if m.args.contains(where: { $0.mode.isOutput }) { guards.insert(.args) }
        return guards
    }

    /// `_Tt_c_procid::update_message`.
    @discardableResult
    public func update(_ message: TtClientMessage, to newState: TtState) throws -> TtStatus {
        let process = try process()
        let (session, body) = try locked { () -> (ClientSession, Encoder) in
            switch newState {
            case .handled where !message.isStartMessage:
                guard message.messageClass == .request else { throw TtStatus.errClass }
                guard process.isHandling(message) else { throw TtStatus.errNotHandler }
            case .abstained:
                guard message.messageClass == .offer else { throw TtStatus.errClass }
            case .rejected:
                guard message.state == .sent || message.state == .started else { throw TtStatus.errState }
            default: break
            }
            guard !message.state.isFinal else { throw TtStatus.errState }
            message.addVoter(process.ref, vote: newState)
            // An observer that was started by the message has no other
            // way to say who it is.
            let handler = message.handler, flags = message.flags
            let observes = message.isStartMessage && handler == nil
            if observes {
                message.handler = process.ref
                message.flags.insert(.observer)
            }
            defer { if observes { message.handler = handler; message.flags = flags } }
            var guards = answerGuards(message)
            if observes { guards.insert(.handler) }
            let encode = encoder(message, guards: guards, updateMode: true)
            return (process.session, { w in w.enum(newState); encode(&w) })
        }
        defer {
            locked {
                message.state = newState
                if process.unvoted === message { process.unvoted = nil }
            }
        }
        try session.send(oneWay: .updateMessage2, body)
        if ClientTrace.shared.isOn {
            let traced = TtMessage(copying: message)
            traced.state = newState
            ClientTrace.shared.record("tt_message_update", traced)
        }
        return .ok
    }

    /// Accepts an offer, or lets a start message's ptype have the messages
    /// that wait for it.
    @discardableResult
    public func accept(_ message: TtClientMessage) throws -> TtStatus {
        let vote = Result { message.messageClass == .offer ? try update(message, to: .accepted) : TtStatus.ok }
        guard message.isStartMessage else { return try vote.get() }
        let unblocked = Result { try unblockPtype(message.handlerPtype.orEmpty) }
        _ = try vote.get()
        return try unblocked.get()
    }

    // MARK: - receive

    /// `_Tt_c_procid::next_message`.
    private func nextMessage(_ process: ClientProcess) throws -> TtClientMessage? {
        let session = locked { process.session }
        // An offer that was passed over counts as an abstention.
        if let passed = locked({ process.unvoted }) {
            _ = try? update(passed, to: .abstained)
            locked { process.unvoted = nil }
        }
        let ref = session.ref
        let incoming: TtClientMessage?, clear: Bool
        do {
            (incoming, clear) = try session.call(.nextMessage, { $0.procid(process) }) { r in
                let list = try r.pointer { r in
                    try r.list { r -> TtClientMessage in
                        let m = TtClientMessage(client: self)
                        try m.decode(from: &r, defaultSession: ref)
                        return m
                    }
                }
                return (list?.first, try r.bool())
            }
        } catch TtStatus.errNoMP {
            process.silenceChannel()
            throw TtStatus.errNoMP
        }
        if clear { process.clearSignal() }
        guard let incoming else { return nil }
        if incoming.reliability.contains(.queue), incoming.scope == .file, let file = incoming.file {
            // We have it already: take away the copy waiting with the file.
            let ptypes = locked { process.declaredPtypes }
            if !ptypes.isEmpty { try? onDatabase(of: file) { _ = try $0.dequeue(for: ptypes, on: file) } }
        }
        return locked { () -> TtClientMessage? in
            // Answers come without their sender, as it is ourselves.
            if incoming.sender?.id.isEmptyTt ?? true { incoming.sender = process.ref }
            if incoming.handler?.id.isEmptyTt ?? false { incoming.handler = nil }
            if incoming.state == .started, process.isProcessing(incoming) {
                incoming.state = .sent
                incoming.setStartMessage(true)
            }
            let message: TtClientMessage
            if let known = messages[incoming.key] {
                known.mergeUpdate(from: incoming, inServer: false)
                message = known
            } else if incoming.flags.contains(.updateXDRMode) {
                return nil // an answer to something already destroyed
            } else {
                messages[incoming.key] = incoming
                message = incoming
            }
            if message.messageClass == .offer, process.isProcessing(message) { process.unvoted = message }
            return message
        }
    }

    /// `tt_message_receive`: the next message, unless there is none or a
    /// callback has taken care of it.
    public func receive() throws -> TtClientMessage? {
        let process = try process()
        guard let message = try nextMessage(process) else { return nil }
        if ClientTrace.shared.isOn { ClientTrace.shared.record("tt_message_receive", message) }
        let pattern = message.pattern
        var pending = message.callbackList
        pending += pattern?.callbackList ?? []
        pending += callbacks(.ptype, message.handlerPtype, message.opnum).reversed()
        pending += callbacks(.otype, message.otype, message.opnum).reversed()
        for callback in pending where callback(message, pattern) == .processed { return nil }
        return message
    }
}
