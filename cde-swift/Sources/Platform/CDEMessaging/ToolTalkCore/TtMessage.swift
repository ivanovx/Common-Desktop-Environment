// `_Tt_message`: the ToolTalk message record and its field-guarded XDR form
// (lib/mp/mp_message.C). Only fields whose guard bit is set travel on the
// wire; the receiver substitutes defaults for the others.

open class TtMessage: @unchecked Sendable {
    public var id: Int32 = 0
    public var messageClass: TtClass = .undefined
    public var state: TtState = .created
    public var paradigm: TtAddress = .procedure
    public var scope: TtScope = .none
    public var reliability: TtDisposition = .discard
    public var opnum: Int32 = -1
    public var status: Int32 = 0
    public var uid: UInt32 = 0
    public var gid: UInt32 = 0
    public var session: TtSessionRef?
    public var sender: TtProcID?
    public var handler: TtProcID?
    public var file: String?
    public var object: String?
    public var op: String?
    public var args: [TtArg] = []
    public var flags: TtMessageFlags = []
    public var otype: String?
    public var senderPtype: String?
    public var handlerPtype: String?
    public var patternID: String?
    public var rsessions: [String?]?
    public var statusString: String?
    public var contexts: [TtMessageContext] = []
    public var abstainers: [TtProcID] = []
    public var accepters: [TtProcID] = []
    public var rejecters: [TtProcID] = []
    /// `_full_msg_guards`: the fields with a non-default value.
    public var fullGuards: TtMessageFields = .defaults

    public init() {}

    /// Field-by-field copy, used for observer snapshots.
    public init(copying m: TtMessage) {
        id = m.id; messageClass = m.messageClass; state = m.state; paradigm = m.paradigm
        scope = m.scope; reliability = m.reliability; opnum = m.opnum; status = m.status
        uid = m.uid; gid = m.gid; session = m.session; sender = m.sender; handler = m.handler
        file = m.file; object = m.object; op = m.op; args = m.args; flags = m.flags
        otype = m.otype; senderPtype = m.senderPtype; handlerPtype = m.handlerPtype
        patternID = m.patternID; rsessions = m.rsessions; statusString = m.statusString
        contexts = m.contexts; fullGuards = m.fullGuards
    }

    /// `_api_id`: messages are identified by id plus sender procid.
    public var key: MessageKey { MessageKey(id: id, sender: sender?.id ?? "") }

    public func isSame(as other: TtMessage) -> Bool {
        id == other.id && sender?.id == other.sender?.id
    }

    public func context(named slot: String?) -> TtMessageContext? {
        contexts.first { $0.slotName.orEmpty == slot.orEmpty }
    }

    // MARK: guard-maintaining setters (mp_message.C)

    public func guardField(_ field: TtMessageFields, _ on: Bool) {
        if on { fullGuards.insert(field) } else { fullGuards.remove(field) }
    }

    public func setStatus(_ value: Int32) { status = value; guardField(.status, true) }
    public func setStatus(_ value: TtStatus) { setStatus(value.rawValue) }
    public func setStatusString(_ value: String?) { statusString = value; guardField(.statusString, !value.isEmptyTt) }
    public func setPatternID(_ value: String?) { patternID = value; guardField(.patternID, !value.isEmptyTt) }
    public func setHandler(_ value: TtProcID?) { handler = value; guardField(.handler, value != nil) }
    public func setOpnum(_ value: Int32) { opnum = value; guardField(.opnum, value != -1) }
    public func setHandlerPtype(_ value: String?) { handlerPtype = value; guardField(.handlerPtype, !value.isEmptyTt) }

    /// `_Tt_message::set_start_message`.
    public func setStartMessage(_ on: Bool) {
        if on {
            setStatus(.wrnStartMessage)
            flags.insert(.isStartMessage)
        } else {
            if status == TtStatus.wrnStartMessage.rawValue {
                guardField(.status, true)
                status = TtStatus.ok.rawValue
            }
            flags.remove(.isStartMessage)
        }
    }

    /// `_Tt_message::add_voter`.
    public func addVoter(_ voter: TtProcID, vote: TtState) {
        guard messageClass == .offer else { return }
        switch vote {
        case .accepted: accepters.append(voter)
        case .rejected: rejecters.append(voter)
        case .abstained: abstainers.append(voter)
        default: return
        }
        guardField(.offerees, true)
    }

    // MARK: XDR

    /// Encodes the message. `guards` selects the fields; `updateMode` sends
    /// only TT_OUT/TT_INOUT arguments (`_TT_MSG_UPDATE_XDR_MODE`).
    public func encode(to w: inout XDRWriter, guards: TtMessageFields, updateMode: Bool) {
        var wireFlags = flags
        if updateMode { wireFlags.insert(.updateXDRMode) } else { wireFlags.remove(.updateXDRMode) }
        w.int(guards.rawValue)
        if guards.contains(.id) { w.int(id) }
        if guards.contains(.messageClass) { w.enum(messageClass) }
        if guards.contains(.state) { w.enum(state) }
        if guards.contains(.paradigm) { w.enum(paradigm) }
        if guards.contains(.scope) { w.enum(scope) }
        if guards.contains(.reliability) { w.enum(reliability) }
        if guards.contains(.opnum) { w.int(opnum) }
        if guards.contains(.status) { w.int(status) }
        if guards.contains(.uid) { w.uint(uid) }
        if guards.contains(.gid) { w.uint(gid) }
        if guards.contains(.session) { (session ?? TtSessionRef(id: nil, address: nil)).encode(to: &w) }
        if guards.contains(.sender) { (sender ?? TtProcID(id: nil)).encode(to: &w) }
        if w.version == 1 {
            w.pointer(handler) { $1.encode(to: &$0) }
        } else if guards.contains(.handler) {
            (handler ?? TtProcID(id: nil)).encode(to: &w)
        }
        if guards.contains(.file) { w.ttString(file) }
        if guards.contains(.object) { w.ttString(object) }
        if guards.contains(.op) { w.ttString(op) }
        if guards.contains(.args) {
            encodeArgs(updateMode ? args.filter { $0.mode.isOutput } : args, to: &w)
        }
        if guards.contains(.flags) { w.int(wireFlags.rawValue) }
        if guards.contains(.otype) { w.ttString(otype) }
        if guards.contains(.senderPtype) { w.ttString(senderPtype) }
        if guards.contains(.handlerPtype) { w.ttString(handlerPtype) }
        if guards.contains(.patternID) { w.ttString(patternID) }
        if guards.contains(.rsessions) { w.stringList(rsessions ?? []) }
        if guards.contains(.statusString) { w.ttString(statusString) }
        if guards.contains(.contexts) { w.list(contexts) { $1.encode(to: &$0) } }
        if guards.contains(.offerees) {
            for list in [abstainers, accepters, rejecters] { w.list(list) { $1.encode(to: &$0) } }
        }
    }

    /// Decodes a message into this (fresh) object. `defaultSession` stands
    /// in for an omitted session field, as `_tt_mp->initial_session` does.
    public func decode(from r: inout XDRReader, defaultSession: TtSessionRef?) throws {
        let guards = TtMessageFields(rawValue: try r.int())
        if guards.contains(.id) { id = try r.int() }
        if guards.contains(.messageClass) { messageClass = try r.enum() }
        state = guards.contains(.state) ? try r.enum() : .sent
        if guards.contains(.paradigm) { paradigm = try r.enum() }
        if guards.contains(.scope) {
            scope = try r.enum()
        } else if r.version > 1 {
            scope = .session
        }
        if guards.contains(.reliability) { reliability = try r.enum() }
        if guards.contains(.opnum) { opnum = try r.int() }
        if guards.contains(.status) { status = try r.int() }
        if guards.contains(.uid) { uid = try r.uint() }
        if guards.contains(.gid) { gid = try r.uint() }
        session = guards.contains(.session) ? try TtSessionRef.decode(from: &r) : defaultSession
        if guards.contains(.sender) { sender = try TtProcID.decode(from: &r) }
        if r.version == 1 {
            handler = try r.pointer { try TtProcID.decode(from: &$0) }
        } else {
            handler = guards.contains(.handler) ? try TtProcID.decode(from: &r) : nil
        }
        if guards.contains(.file) { file = try r.ttString() }
        if guards.contains(.object) { object = try r.ttString() }
        if guards.contains(.op) { op = try r.ttString() }
        if guards.contains(.args) { args = try decodeArgs(from: &r) }
        if guards.contains(.flags) {
            flags = TtMessageFlags(rawValue: try r.int())
            flags.remove(.isRemote)
        }
        if guards.contains(.otype) { otype = try r.ttString() }
        if guards.contains(.senderPtype) { senderPtype = try r.ttString() }
        if guards.contains(.handlerPtype) { handlerPtype = try r.ttString() }
        if guards.contains(.patternID) { patternID = try r.ttString() }
        if guards.contains(.rsessions) { rsessions = try r.stringList() }
        if guards.contains(.statusString) { statusString = try r.ttString() }
        if guards.contains(.contexts) { contexts = try r.list { try TtMessageContext.decode(from: &$0) } }
        if guards.contains(.offerees) {
            abstainers = try r.list { try TtProcID.decode(from: &$0) }
            accepters = try r.list { try TtProcID.decode(from: &$0) }
            rejecters = try r.list { try TtProcID.decode(from: &$0) }
        }
        // A message carrying paradigm or state is a new message: its guards
        // replace the defaults; otherwise they are merged (see mp_message.C).
        if !guards.intersection([.paradigm, .state]).isEmpty {
            fullGuards = guards
        } else {
            fullGuards.formUnion(guards)
        }
    }

    /// `_Tt_message::update_message` as run inside the server: merges the
    /// values a handler or voter sent back into the server's copy.
    public func mergeUpdate(from m: TtMessage, inServer: Bool) {
        let mguards = m.fullGuards
        fullGuards.formUnion(mguards)
        if !inServer {
            if mguards.contains(.state) { state = m.state }
            if mguards.contains(.reliability) { reliability = m.reliability }
            if paradigm == .object || paradigm == .otype, mguards.contains(.scope) { scope = m.scope }
            if mguards.contains(.patternID), !m.patternID.isEmptyTt { patternID = m.patternID }
            if mguards.contains(.handler) { handler = m.handler }
            if mguards.contains(.handlerPtype) { handlerPtype = m.handlerPtype }
            if mguards.contains(.opnum) { setOpnum(m.opnum) }
        }
        if mguards.contains(.status) { status = m.status }
        if mguards.contains(.statusString) { setStatusString(m.statusString) }
        if mguards.contains(.offerees) {
            abstainers = m.abstainers
            accepters = m.accepters
            rejecters = m.rejecters
        }
        if m.state == .handled || m.state == .failed {
            if mguards.contains(.object) { object = m.object }
            if mguards.contains(.file) { file = m.file }
            if mguards.contains(.contexts) { contexts = m.contexts }
            if mguards.contains(.args), !args.isEmpty, !m.args.isEmpty {
                var incoming = m.args.makeIterator()
                for index in args.indices where args[index].mode.isOutput {
                    guard let value = incoming.next() else { break }
                    args[index].value = value.value
                }
            }
        }
        if m.state.isFinal || m.state == .returned { flags.remove(.awaitingReply) }
    }
}

/// Identity of a message across copies (`_Tt_message::is_equal`).
public struct MessageKey: Hashable, Sendable {
    public let id: Int32
    public let sender: String
}
