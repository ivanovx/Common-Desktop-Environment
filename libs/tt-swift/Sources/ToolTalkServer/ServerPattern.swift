import ToolTalkCore

/// `_Tt_s_pattern`: a registered pattern and its owner.
final class ServerPattern: @unchecked Sendable {
    var pattern: TtPattern
    /// The ptype whose signature produced this pattern, if any.
    let generatingPtype: String?
    var timestamp = 0
    var inSession = false
    unowned let owner: ServerProcess
    var callback: ((ServerMessage) -> Void)?

    var id: String { pattern.id.orEmpty }
    var category: TtCategory { pattern.category }

    init(_ pattern: TtPattern, owner: ServerProcess, generatingPtype: String? = nil) {
        self.pattern = pattern
        self.owner = owner
        self.generatingPtype = generatingPtype
    }

    /// The pattern a ptype signature stands for.
    convenience init(signature s: TtSignature, ptype: String, id: String, owner: ServerProcess) {
        var p = TtPattern(id: id)
        p.category = s.category
        p.scopes = s.scope.bit
        p.ops = [s.op]
        if s.opnum != -1 { p.opnums = [s.opnum] }
        if s.category != .observe { p.handlerPtypes = [s.ptid] }
        if s.otid.isEmptyTt {
            p.paradigms = TtAddress.procedure.bit
        } else {
            p.otypes = [s.otid]
            p.paradigms = TtAddress.otype.bit | TtAddress.object.bit
        }
        p.reliabilities = Int32(1) << s.reliability.rawValue
        p.classes = s.messageClass.bit
        p.args = s.args
        p.contexts = (s.contexts ?? []).map { TtPatternContext(slotName: $0) }
        self.init(p, owner: owner, generatingPtype: ptype)
    }

    /// `_Tt_s_pattern::match`: 0 is a mismatch; 1 means only wildcards
    /// matched; each specific field that matched adds to the score.
    /// Reads the message only, so patterns can be scored in parallel.
    func match(_ m: ServerMessage) -> Int {
        if let promise = m.observer {
            guard generatingPtype == promise.ptid else { return 0 }
        } else if generatingPtype != nil, category == .observe {
            return 0
        }
        let p = pattern
        var score = 1

        func listed(_ value: String?, _ list: [String?]?) -> Bool {
            guard let list, !list.isEmpty else { return true }
            guard let value, !value.isEmpty, list.contains(value) else { return false }
            score += 1
            return true
        }
        func masked(_ mask: Int32, _ bit: Int32) -> Bool {
            guard mask != 0 else { return true }
            guard mask & bit != 0 else { return false }
            score += 1
            return true
        }

        if let ops = p.ops, !ops.isEmpty {
            // The op was already matched by the index, except when a
            // point-to-point message looks for callbacks.
            if m.paradigm == .handler { guard listed(m.op, ops) else { return 0 } }
            score += 1
        }
        guard masked(p.reliabilities, Int32(1) << m.currentReliability.rawValue),
              masked(p.states, m.currentState.bit),
              masked(p.classes, m.messageClass.bit | TtClass.undefined.bit),
              masked(p.paradigms, m.paradigm.bit),
              listed(m.handler?.id, p.handlers),
              listed(m.currentPtype, p.handlerPtypes),
              matchScope(m, &score) else { return 0 }
        if m.currentScope == .session { guard listed(m.file, p.files) else { return 0 } }
        guard listed(m.object, p.objects), listed(m.otype, p.otypes),
              listed(m.sender?.id, p.senders), listed(m.senderPtype, p.senderPtypes) else { return 0 }
        if let args = p.args, !args.isEmpty {
            guard m.args.count >= args.count else { return 0 }
            for (wanted, actual) in zip(args, m.args) {
                let points = wanted.matchScore(actual)
                if points <= 0 { return 0 }
                score += points
            }
        }
        for slot in p.contexts ?? [] {
            guard let context = m.context(named: slot.slotName) else { return 0 }
            let values = slot.values ?? []
            guard values.isEmpty || values.contains(where: { value in
                context.value.map { value.sameValue(as: $0) } ?? false
            }) else { return 0 }
        }
        return score + 1
    }

    private func matchScope(_ m: ServerMessage, _ score: inout Int) -> Bool {
        let accepted: Int32
        switch m.currentScope {
        case .session: accepted = TtScope.session.bit | TtScope.both.bit
        case .file: accepted = TtScope.file.bit | TtScope.both.bit
        case .both: accepted = TtScope.session.bit | TtScope.file.bit | TtScope.both.bit
        case .fileInSession: accepted = TtScope.fileInSession.bit
        default: return false
        }
        guard pattern.scopes & accepted != 0 else { return false }
        let files = pattern.files ?? []
        let fileMatches = !m.file.isEmptyTt && files.contains(m.file)
        let sessions = pattern.sessions ?? []
        if m.currentScope == .file {
            if fileMatches { score += 1 }
            return fileMatches
        }
        guard let session = m.session, !sessions.isEmpty else { return false }
        switch m.currentScope {
        case .session:
            return inSession
        case .fileInSession:
            guard sessions.contains(where: session.has(id:)) else { return false }
            if files.isEmpty { return true }
            if fileMatches { score += 1 }
            return fileMatches
        default:
            if fileMatches { score += 1 }
            return fileMatches || sessions.contains(where: session.has(id:))
        }
    }
}

/// The best handler found so far (`_Tt_s_message::match_handler`). PUSH
/// beats ROTATE beats HANDLE; within one category the better score wins, then
/// the newest PUSH, the least recently used ROTATE, or the first HANDLE.
struct BestHandler {
    var category: TtCategory = .undefined
    var score = 0
    var timestamp = 0

    private static func rank(_ category: TtCategory) -> Int {
        switch category {
        case .handle: return 1
        case .handleRotate: return 2
        case .handlePush: return 3
        default: return 0
        }
    }

    /// Takes the candidate if it is better and says whether it did.
    mutating func offer(_ category: TtCategory, score: Int, timestamp: Int) -> Bool {
        guard score > 0 else { return false }
        let old = Self.rank(self.category), new = Self.rank(category)
        if new < old { return false }
        if new == old {
            if score < self.score { return false }
            if score == self.score {
                switch category {
                case .handlePush: if timestamp <= self.timestamp { return false }
                case .handleRotate: if timestamp > self.timestamp { return false }
                default: return false
                }
            }
        }
        self = BestHandler(category: category, score: score, timestamp: timestamp)
        return true
    }
}
