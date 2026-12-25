import Foundation
import ToolTalkCore

/// `_Tt_s_message`: a message as the router sees it.
///
/// A *promise copy* stands for a static observer: it carries the observer's
/// own scope, disposition, opnum, ptype and state, while the fields inherited
/// from `TtMessage` keep the values every recipient is shown.
final class ServerMessage: TtMessage, @unchecked Sendable {
    struct Observer {
        var ptid: String
        var opnum: Int32
        var reliability: TtDisposition
        var scope: TtScope
        var state: TtState = .sent
    }

    var observer: Observer?
    var original: ServerMessage?
    var promises: [Observer] = []
    var tried: Set<String> = []
    var stateReported: Int32 = 0
    var votesPending = 0
    var lastMatched = 0
    /// True while a message already queued is offered to new patterns.
    var isRedelivery = false
    private var wireGuards: TtMessageFields?
    private var wireUpdateMode = false

    var isHandlerCopy: Bool { observer == nil }

    override init() { super.init() }

    init(copying m: ServerMessage, observer o: Observer?) {
        super.init(copying: m)
        lastMatched = m.lastMatched
        original = m
        if var o {
            o.state = m.state
            observer = o
        } else {
            state = m.currentState
        }
    }

    // Values that a promise copy shadows.
    var currentState: TtState { observer?.state ?? state }
    var currentScope: TtScope { observer?.scope ?? scope }
    var currentReliability: TtDisposition { observer?.reliability ?? reliability }
    var currentPtype: String { observer?.ptid ?? handlerPtype.orEmpty }
    var wantsStart: Bool { currentReliability.contains(.start) }
    var wantsQueue: Bool { currentReliability.contains(.queue) }

    func setState(_ value: TtState) {
        if observer != nil { observer!.state = value; return }
        state = value
        guardField(.state, value != .sent)
    }

    func setScope(_ value: TtScope) {
        if observer != nil { observer!.scope = value; return }
        scope = value
        guardField(.scope, value != .session)
    }

    func setReliability(_ value: TtDisposition) {
        if observer != nil { observer!.reliability = value; return }
        reliability = value
        guardField(.reliability, value != .discard)
    }

    /// The sender's own copy, where votes on an offer are counted.
    var root: ServerMessage {
        var message = self
        while let next = message.original { message = next }
        return message
    }

    /// `_Tt_procid::processing`: is `procid` handling or voting on this?
    func isProcessed(by procid: String) -> Bool {
        if currentState.isFinal { return false }
        if let handler { return !procid.isEmpty && handler.id == procid }
        return messageClass == .offer
    }

    // MARK: wire forms

    func prepareForHandler() {
        var guards = fullGuards
        if state == .started { guards.insert(.state) } else { guards.remove(.state) }
        wireGuards = guards
        wireUpdateMode = false
    }

    /// The sender still has its copy, so only what a handler may have
    /// changed goes back.
    func prepareForSender() {
        var guards: TtMessageFields = [.id, .state, .status, .flags]
        switch paradigm {
        case .object, .otype: guards.formUnion([.scope, .reliability])
        case .procedure: guards.insert(.reliability)
        default: break
        }
        if reliability == .discard { guards.remove(.reliability) }
        guards.formUnion(fullGuards.intersection([
            .scope, .statusString, .file, .object, .args, .contexts, .offerees,
            .handlerPtype, .handler, .patternID, .opnum,
        ]))
        wireGuards = guards
        wireUpdateMode = true
    }

    func encodeForDelivery(to w: inout XDRWriter) {
        encode(to: &w, guards: wireGuards ?? fullGuards, updateMode: wireUpdateMode)
    }
}
