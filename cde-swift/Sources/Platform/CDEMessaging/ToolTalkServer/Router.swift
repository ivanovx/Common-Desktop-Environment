// The heart of the session: matching, delivery and the life cycle of
// messages (slib/mp_s_message.C, mp_s_procid.C, mp_s_session.C). Launching
// of ptypes and traffic between sessions are in extensions next to it.
//
// Concurrency model. Connections are served by their own threads, which
// decode requests and encode replies in parallel. The router state is
// guarded by one lock, held only while a message is matched and queued.
// Nothing that can block on a peer happens under it: wake-ups are one
// non-blocking byte, calls to other sessions run on their own queue, and
// process exits are awaited by separate threads. Against a large pattern set
// the (pure) scoring itself is spread over the cores.

import Foundation
import ToolTalkCore

public final class SessionRouter: @unchecked Sendable {
    public let session: TtSessionRef
    public let address: String
    public let trace = SessionTrace()
    var display: String?
    /// Called, outside the lock, when a type database file was saved.
    var typesChanged: (@Sendable () -> Void)?

    private let lock = NSLock()
    var processes: [String: ServerProcess] = [:]
    private var patternsByOp: [String: [ServerPattern]] = [:]
    private var patternsWithoutOp: [ServerPattern] = []
    var types = TtTypeDatabase()
    var signaturesByOp: [String: [TtSignature]] = [:]
    var children: [String: [String]] = [:]
    var ptypeRuntime: [String: PtypeRuntime] = [:]
    private var queued: [ServerMessage] = []
    private var fileScope: [String: Int] = [:]
    var properties: [(name: String, values: [[UInt8]?])] = []
    private var now = 1
    private var lastObserverRegistered = 1
    private var nextKey: UInt64 = 0
    private var nextPattern = 0
    private let startTime = UInt64(Date().timeIntervalSince1970)

    let remoteQueue = DispatchQueue(label: "tooltalk.remote-sessions")
    var remoteConnections: [String: RPCConnection] = [:] // remoteQueue only
    /// From this many candidates on, patterns are scored in parallel.
    private static let parallelThreshold = 512

    public init(session: TtSessionRef) {
        self.session = session
        address = session.address.orEmpty
    }

    func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    // MARK: - processes

    /// `find_proc`.
    func process(_ procid: TtProcID?, create: Bool, version: Int32 = TtProtocol.rpcVersion) -> ServerProcess? {
        guard let procid, !procid.key.isEmpty else { return nil }
        if let known = processes[procid.key] { return known }
        guard create else { return nil }
        let new = ServerProcess(procid, version: version)
        processes[procid.key] = new
        return new
    }

    func allocateKey() -> String {
        defer { nextKey += 1 }
        return ttBase64(nextKey) + "." + ttBase64(startTime)
    }

    /// Installs the wake-up channel and watches it: the client never writes
    /// to it, so any event there means the client is gone.
    func attach(_ channel: StreamSocket, to id: String, startToken: String?) {
        let installed: Bool = locked {
            guard let p = processes[id] else { return false }
            if let startToken, !startToken.isEmpty { p.startToken = startToken }
            p.channel = channel
            activate(p)
            return true
        }
        guard installed else { channel.close(); return }
        let watcher = Thread { [weak self] in
            while let bytes = try? channel.readSome(), !bytes.isEmpty {}
            self?.channelClosed(channel, id: id)
        }
        watcher.stackSize = 256 << 10
        watcher.start()
    }

    private func channelClosed(_ channel: StreamSocket, id: String) {
        locked {
            guard let p = processes[id], p.channel === channel || !p.isActive else { return }
            let last = p.onExitMessages
            p.onExitMessages = []
            for m in last {
                dispatch(m)
                deliverToObserversAndHandlers(m)
            }
            deactivate(p)
            processes[id] = nil
        }
    }

    func close(_ p: ServerProcess) {
        p.onExitMessages = []
        deactivate(p)
        processes[p.id] = nil
    }

    func activate(_ p: ServerProcess) {
        guard !p.isActive, p.channel != nil || p.isInternal else { return }
        p.isActive = true
        if !p.patterns.isEmpty { patternAdded() }
        if !p.undelivered.isEmpty, !signal(p) { return deactivate(p) }
        if !p.startToken.isEmpty {
            let token = p.startToken
            p.startToken = ""
            if types.ptypes[token] != nil { ptypeStarted(token, by: p) }
        }
    }

    private func deactivate(_ p: ServerProcess) {
        guard p.isActive else { return }
        p.isActive = false
        // Wakes the watcher thread, which then drops the last reference.
        p.channel?.shutdownBoth()
        p.channel = nil

        let unread = p.undelivered, unanswered = p.delivered
        p.undelivered = []
        p.delivered = []
        // Patterns go first, so that nothing below is offered to them.
        for pattern in p.patterns { unindex(pattern) }
        p.patterns = []
        for m in unread where m.isProcessed(by: p.id) { abandon(m, by: p) }
        for m in unanswered { abandon(m, by: p) }
    }

    private func abandon(_ m: ServerMessage, by p: ServerProcess) {
        m.setStatus(.errProcid)
        changeState(m, by: p.procid, to: m.messageClass == .offer ? .abstained : .failed)
        m.tried.remove(p.id)
    }

    private func signal(_ p: ServerProcess) -> Bool {
        guard let channel = p.channel else { return false }
        if p.isSignalled { return true }
        p.isSignalled = true
        return channel.sendByte(UInt8(ascii: "s"))
    }

    /// `_Tt_s_procid::add_message`.
    @discardableResult
    func add(_ m: ServerMessage, to p: ServerProcess) -> Bool {
        guard p.isActive else { return false }
        if p.version < TtProtocol.offerRPCVersion, m.messageClass == .offer {
            changeState(m, by: p.procid, to: .abstained)
            return true
        }
        if let index = p.undelivered.firstIndex(where: { $0 === m }) {
            // Still unread from an earlier state: only its place changes.
            p.undelivered.remove(at: index)
            p.undelivered.append(m)
            return true
        }
        trace.record("\(m.op.orEmpty) => procid <\(p.id)>", m)
        p.undelivered.append(m)
        if m.messageClass == .offer { m.root.votesPending += 1 }
        if p.isInternal {
            runInternal(p)
            return true
        }
        if signal(p) { return true }
        deactivate(p)
        return false
    }

    /// `_Tt_s_procid::next_message`: the message and "clear the channel".
    func nextMessage(for p: ServerProcess) -> (message: ServerMessage?, clearSignal: Bool) {
        guard !p.undelivered.isEmpty else {
            defer { p.isSignalled = false }
            return (nil, p.isSignalled)
        }
        let m = p.undelivered.removeFirst()
        if m.messageClass == .request || m.messageClass == .offer {
            if m.isProcessed(by: p.id) {
                m.prepareForHandler()
                p.delivered.append(m)
            } else if m.sender?.id == p.id {
                m.prepareForSender()
            }
        }
        var clear = false
        if p.undelivered.isEmpty {
            clear = p.isSignalled
            p.isSignalled = false
        }
        return (m, clear)
    }

    /// `_Tt_s_procid::update_message`: a handler or voter reports back.
    func update(_ m: ServerMessage, to newState: TtState, by p: ServerProcess) {
        if m.flags.contains(.isStartMessage) {
            ptypeReplied(m.handlerPtype.orEmpty)
            m.setStartMessage(false)
        }
        guard let index = p.delivered.firstIndex(where: { $0.isSame(as: m) }) else { return }
        let known = p.delivered.remove(at: index)
        if known !== m {
            m.setState(newState)
            known.mergeUpdate(from: m, inServer: true)
        }
        switch newState {
        case .failed, .rejected, .handled, .accepted, .abstained:
            changeState(known, by: p.procid, to: newState)
        default: break
        }
    }

    // MARK: - patterns

    func newPatternID() -> String {
        nextPattern += 1
        return "\(nextPattern):\(address)"
    }

    @discardableResult
    func add(_ pattern: ServerPattern, to p: ServerProcess) -> TtStatus {
        pattern.inSession = (pattern.pattern.sessions ?? []).contains { session.has(id: $0) }
        if p.patterns.contains(where: { $0.id == pattern.id }) { return .errInvalid }
        let fileScoped = pattern.pattern.scopes & (TtScope.file.bit | TtScope.both.bit) != 0
        if fileScoped, pattern.category == .handlePush || pattern.category == .handleRotate { return .errUnimp }
        now += 1
        if pattern.category == .observe { lastObserverRegistered = now }
        if pattern.category == .handlePush { pattern.timestamp = now }
        activate(p)

        let ops = pattern.pattern.ops ?? []
        if ops.isEmpty {
            patternsWithoutOp.append(pattern)
        } else {
            for op in Set(ops.map(\.orEmpty)) { patternsByOp[op, default: []].append(pattern) }
        }
        p.patterns.append(pattern)
        if fileScoped { for file in pattern.pattern.files ?? [] { countFileScope(file.orEmpty, 1) } }
        return .ok
    }

    func unindex(_ pattern: ServerPattern) {
        let ops = pattern.pattern.ops ?? []
        if ops.isEmpty {
            patternsWithoutOp.removeAll { $0 === pattern }
        } else {
            for op in Set(ops.map(\.orEmpty)) {
                patternsByOp[op]?.removeAll { $0 === pattern }
                if patternsByOp[op]?.isEmpty == true { patternsByOp[op] = nil }
            }
        }
        if pattern.pattern.scopes & (TtScope.file.bit | TtScope.both.bit) != 0 {
            for file in pattern.pattern.files ?? [] { countFileScope(file.orEmpty, -1) }
        }
    }

    func removePattern(_ id: String, from p: ServerProcess) -> TtStatus {
        guard let index = p.patterns.firstIndex(where: { $0.id == id }) else { return .wrnNotFound }
        unindex(p.patterns.remove(at: index))
        return .ok
    }

    private func countFileScope(_ file: String, _ delta: Int) {
        let count = (fileScope[file] ?? 0) + delta
        fileScope[file] = count > 0 ? count : nil
    }

    func isInFileScope(_ file: String?) -> Bool { fileScope[file.orEmpty] != nil }

    // MARK: - joining

    private func setSession(_ joined: Bool, for p: ServerProcess) {
        let scopes = TtScope.session.bit | TtScope.fileInSession.bit | TtScope.both.bit
        for pattern in p.patterns where pattern.pattern.scopes & scopes != 0 {
            var list = pattern.pattern.sessions ?? []
            list.removeAll { $0 == address }
            if joined { list.append(address) }
            pattern.pattern.sessions = list
            pattern.inSession = joined
        }
    }

    func joinSession(_ p: ServerProcess) -> TtStatus {
        setSession(true, for: p)
        activate(p)
        if p.isActive { patternAdded() }
        return .ok
    }

    func quitSession(_ p: ServerProcess) -> TtStatus {
        setSession(false, for: p)
        return .ok
    }

    /// The warnings tell the client library what to do with the file's
    /// session list: NOTFOUND nothing, STALE_OBJID update it.
    func joinFile(_ path: String, _ p: ServerProcess) -> TtStatus {
        var found = false
        for pattern in p.patterns {
            let scopes = pattern.pattern.scopes
            if scopes & TtScope.file.bit != 0 { found = true }
            guard scopes & (TtScope.file.bit | TtScope.fileInSession.bit) != 0 else { continue }
            var files = pattern.pattern.files ?? []
            guard !files.contains(path) else { continue }
            files.append(path)
            pattern.pattern.files = files
            if scopes & TtScope.file.bit != 0 { countFileScope(path, 1) }
        }
        guard found else { return .wrnNotFound }
        p.joinedFiles.insert(path)
        return processes.values.filter { $0.joinedFiles.contains(path) }.count == 1 ? .wrnStaleObjid : .ok
    }

    func quitFile(_ path: String, _ p: ServerProcess) -> TtStatus {
        var found = false
        for pattern in p.patterns {
            let scopes = pattern.pattern.scopes
            if scopes & TtScope.file.bit != 0 { found = true }
            guard scopes & (TtScope.file.bit | TtScope.fileInSession.bit) != 0,
                  let files = pattern.pattern.files, files.contains(path) else { continue }
            pattern.pattern.files = files.filter { $0 != path }
            if scopes & TtScope.file.bit != 0 { countFileScope(path, -1) }
        }
        guard found else { return .wrnNotFound }
        p.joinedFiles.remove(path)
        return isInFileScope(path) ? .ok : .wrnStaleObjid
    }

    func changeContext(_ context: TtMessageContext, of p: ServerProcess, join: Bool) -> TtStatus {
        guard let value = context.value else { return .ok }
        for pattern in p.patterns {
            guard var contexts = pattern.pattern.contexts,
                  let slot = contexts.firstIndex(where: { $0.slotName.orEmpty == context.slotName.orEmpty }) else { continue }
            var values = contexts[slot].values ?? []
            if join {
                values.append(value)
            } else if let index = values.firstIndex(where: { $0.sameValue(as: value) }) {
                values.remove(at: index)
            }
            contexts[slot].values = values
            pattern.pattern.contexts = contexts
        }
        return .ok
    }

    // MARK: - dispatch

    /// `_Tt_s_message::dispatch`: static matching of a new message.
    func dispatch(_ m: ServerMessage) {
        m.setState(.sent)
        guard m.sender != nil else { return fail(m, .errProcid) }
        if m.session == nil { m.session = session }
        if m.session?.address == address { m.flags.remove(.isRemote) } else { m.flags.insert(.isRemote) }
        trace.record("\(m.op.orEmpty) dispatch", m)

        switch m.paradigm {
        case .handler: dispatchToHandler(m)
        case .object, .otype: dispatchToObject(m)
        default: dispatchToProcedure(m)
        }
    }

    func fail(_ m: ServerMessage, _ status: TtStatus) {
        m.setStatus(status)
        changeState(m, by: nil, to: .failed)
    }

    private func dispatchToHandler(_ m: ServerMessage) {
        var sent = false
        if let p = process(m.handler, create: false) {
            m.handler = p.procid
            var best = BestHandler()
            // Only to find the pattern whose callback is to run.
            for pattern in p.patterns.reversed()
            where best.offer(pattern.category, score: pattern.match(m), timestamp: pattern.timestamp) {
                m.setPatternID(pattern.id)
            }
            sent = add(m, to: p)
        }
        // Another session may know the handler of a file-scoped message.
        if !sent, m.scope != .file, m.scope != .both { fail(m, .errProcid) }
    }

    private func dispatchToObject(_ m: ServerMessage) {
        guard let otype = types.otypes[m.otype.orEmpty] else { return fail(m, .errOtype) }
        if m.flags.contains(.isSuper) {
            let signatures = (otype.handleSignatures ?? []) + (otype.observeSignatures ?? [])
            guard let parent = signatures.first(where: { match($0, m) > 0 })?.superOtid, !parent.isEmpty else {
                return fail(m, .errOtype)
            }
            m.otype = parent
            m.flags.remove(.isSuper)
        }
        dispatchToProcedure(m)
    }

    private func match(_ s: TtSignature, _ m: ServerMessage) -> Int {
        s.match(scope: m.scope, messageClass: m.messageClass, op: m.op, args: m.args,
                otype: m.otype, contexts: m.contexts)
    }

    private func dispatchToProcedure(_ m: ServerMessage) {
        if !m.handlerPtype.isEmptyTt, types.ptypes[m.handlerPtype.orEmpty] == nil { return fail(m, .errPtype) }
        var best = BestHandler(), chosen: TtSignature?
        for s in (signaturesByOp[m.op.orEmpty] ?? []).reversed() {
            let score = match(s, m)
            guard score > 0 else { continue }
            if s.category == .observe {
                m.flags.insert(.observersMatch)
                m.promises.append(.init(ptid: s.ptid.orEmpty, opnum: s.opnum, reliability: s.reliability, scope: s.scope))
            } else if best.offer(s.category, score: score, timestamp: Int(s.timestamp)) {
                chosen = s
            }
        }
        if let s = chosen {
            m.setOpnum(s.opnum)
            m.setHandlerPtype(s.ptid)
            m.setReliability(s.reliability)
            if !s.otid.isEmptyTt { m.setScope(s.scope) }
        }
        if m.currentScope == .none, m.messageClass == .request || m.messageClass == .offer { fail(m, .errScope) }
    }

    /// `_Tt_s_message::qmsg_info`.
    func queueInfo(for m: ServerMessage) -> TtQueuedMessageInfo? {
        if m.scope == .file, m.wantsQueue, !m.handlerPtype.isEmptyTt { return nil }
        let promises = m.promises.filter { $0.scope == .file && $0.reliability.contains(.queue) }
        guard !promises.isEmpty else { return nil }
        var info = TtQueuedMessageInfo()
        info.messageID = m.id
        info.sender = m.sender?.id
        info.categories = promises.map { _ in TtCategory.observe.rawValue }
        info.ptypes = promises.map(\.ptid)
        return info
    }

    // MARK: - delivery

    func deliverToObserversAndHandlers(_ m: ServerMessage) {
        // Promises first: handling the original may change its state.
        for promise in m.promises { deliver(ServerMessage(copying: m, observer: promise)) }
        deliver(m)
        countBallots(m, last: m.sender)
    }

    /// Scores every candidate. Order is newest first, patterns without an op
    /// before those with it, as the original lists had it.
    private func scoredCandidates(_ m: ServerMessage, observers: Bool) -> [(ServerPattern, Int)] {
        let lookForHandler = m.isHandlerCopy && !m.flags.contains(.observersOnly) && m.currentState == .sent
        func wanted(_ p: ServerPattern) -> Bool {
            guard p.owner.isActive else { return false }
            if p.category == .observe { return observers }
            return lookForHandler && p.category.isHandler && !m.tried.contains(p.owner.id)
        }
        let byOp = patternsByOp[m.op.orEmpty] ?? []
        if byOp.count + patternsWithoutOp.count < Self.parallelThreshold {
            var out: [(ServerPattern, Int)] = []
            for list in [patternsWithoutOp, byOp] {
                for p in list.reversed() where wanted(p) {
                    let score = p.match(m)
                    if score > 0 { out.append((p, score)) }
                }
            }
            return out
        }
        let all = (patternsWithoutOp.reversed() + byOp.reversed()).filter(wanted)
        var scores = [Int](repeating: 0, count: all.count)
        let chunk = 128
        scores.withUnsafeMutableBufferPointer { buffer in
            let out = ScoreBuffer(buffer: buffer) // each part writes its own range
            DispatchQueue.concurrentPerform(iterations: (all.count + chunk - 1) / chunk) { part in
                for i in (part * chunk)..<min((part + 1) * chunk, all.count) { out.buffer[i] = all[i].match(m) }
            }
        }
        return zip(all, scores).filter { $0.1 > 0 }
    }

    private struct ScoreBuffer: @unchecked Sendable {
        let buffer: UnsafeMutableBufferPointer<Int>
    }

    /// `_Tt_s_message::deliver`; false means nobody took the message.
    @discardableResult
    func deliver(_ m: ServerMessage, observers: Bool = true) -> Bool {
        var observers = observers
        while true {
            if observers { m.lastMatched = now }
            var best = BestHandler(), chosen: ServerPattern?
            var observed = false
            if m.paradigm != .handler {
                for (pattern, score) in scoredCandidates(m, observers: observers) {
                    if pattern.category == .observe {
                        let copy = m.isHandlerCopy ? ServerMessage(copying: m, observer: nil) : m
                        copy.setPatternID(pattern.id)
                        if add(copy, to: pattern.owner) {
                            m.flags.insert(.observersMatch)
                            observed = true
                        }
                    } else if best.offer(pattern.category, score: score, timestamp: pattern.timestamp) {
                        chosen = pattern
                    }
                }
            }
            guard m.isHandlerCopy else {
                if observed { return true }
                handleNoRecipients(m)
                return false
            }
            if let chosen {
                m.setPatternID(chosen.id)
                now += 1
                if chosen.category == .handleRotate { chosen.timestamp = now }
                m.setHandler(chosen.owner.procid)
                m.setState(.sent)
                if add(m, to: chosen.owner) { return true }
                // That client just died and its patterns are gone; look again
                // unless its exit already settled the message.
                guard !m.state.isFinal else { return true }
                m.setHandler(nil)
                observers = false
                continue
            }
            if m.paradigm == .handler, process(m.handler, create: false) != nil { return true }
            let open = m.messageClass == .request && [.sent, .created, .started].contains(m.state)
            let disposable = m.messageClass != .request && (m.wantsStart || m.wantsQueue)
            if open || disposable || m.paradigm == .handler {
                handleNoRecipients(m)
                return false
            }
            return true
        }
    }

    /// `_Tt_s_message::handle_no_recipients`: try the file's other sessions,
    /// then honour the disposition.
    private func handleNoRecipients(_ m: ServerMessage) {
        if m.flags.contains(.observersOnly) || m.isRedelivery { return }
        if m.isHandlerCopy, m.currentScope == .file || m.currentScope == .both {
            let others = (m.rsessions ?? []).compactMap { $0 }.filter { !session.has(id: $0) }
            m.rsessions = []
            if !others.isEmpty { return delegate(m, to: others) }
            if m.flags.contains(.isRemote) { return fail(m, .errNoMatch) }
        }
        performDisposition(m)
    }

    func performDisposition(_ m: ServerMessage) {
        var attempted = false
        if m.wantsStart {
            guard changeState(m, by: nil, to: .started) == .ok else {
                m.setReliability(.discard)
                return fail(m, .errPtypeStart)
            }
            attempted = true
        }
        if m.wantsQueue, m.stateReported & TtState.queued.bit == 0 {
            guard changeState(m, by: nil, to: .queued) == .ok else {
                changeState(m, by: nil, to: .failed)
                return
            }
            attempted = true
        }
        if !attempted, m.isHandlerCopy || m.wantsStart || m.wantsQueue { fail(m, .errNoMatch) }
    }

    // MARK: - states

    @discardableResult
    func changeState(_ m: ServerMessage, by changer: TtProcID?, to requested: TtState) -> TtStatus {
        var s = requested
        // Offers do not fail; they are abstained from or returned.
        if m.messageClass == .offer, s == .failed {
            s = changer == nil || changer?.id == m.sender?.id ? .returned : .abstained
        }
        switch s {
        case .rejected, .accepted, .abstained: break
        default:
            if m.stateReported & s.bit != 0 { return .ok }
            m.stateReported |= s.bit
        }
        let old = m.currentState
        m.setState(s)
        trace.record("\(m.op.orEmpty) \(old) => \(s)", m)

        var status = TtStatus.ok
        switch s {
        case .handled, .failed, .returned:
            if needsObserverMatch(m) {
                for promise in m.promises { deliver(ServerMessage(copying: m, observer: promise)) }
                deliver(m)
            }
            report(m)
        case .rejected: rejected(m)
        case .queued: status = queue(m)
        case .started: status = start(m)
        default: break
        }
        if let voter = changer ?? (s == .rejected ? nil : m.sender) { vote(m, by: voter, s) }
        return status
    }

    private func needsObserverMatch(_ m: ServerMessage) -> Bool {
        m.lastMatched == 0 || m.flags.contains(.observersMatch) || m.lastMatched < lastObserverRegistered
    }

    /// Tells the sender about a state change of a request or offer.
    func report(_ m: ServerMessage) {
        guard (m.isHandlerCopy && m.messageClass == .request) || m.messageClass == .offer else { return }
        if m.flags.contains(.isRemote) { return reportToRemote(m) }
        if let sender = process(m.sender, create: false) { add(m, to: sender) }
    }

    private func rejected(_ m: ServerMessage) {
        guard m.messageClass == .request else { return }
        if let handler = m.handler {
            m.stateReported &= ~TtState.started.bit
            m.tried.insert(handler.key)
            m.setHandler(nil)
        }
        m.setState(.sent)
        deliver(m, observers: false)
    }

    private func queue(_ m: ServerMessage) -> TtStatus {
        guard types.ptypes[m.currentPtype] != nil else { return .errPtype }
        switch m.currentScope {
        case .session, .fileInSession:
            if !queued.contains(where: { $0.isSame(as: m) && $0.currentState == m.currentState
                && $0.currentPtype == m.currentPtype }) { queued.append(m) }
        case .file, .both:
            m.setStatus(.errUnimp)
            return .errUnimp
        default: return .errScope
        }
        redeliverToObservers(m)
        return .ok
    }

    func redeliverToObservers(_ m: ServerMessage) {
        report(m)
        if needsObserverMatch(m) { deliver(m) }
    }

    /// New patterns or sessions may take messages queued earlier. (The C
    /// server failed a queue-only request here on the first pattern that did
    /// not match it; it stays queued instead.)
    func patternAdded() {
        for m in queued {
            m.setState(.sent)
            m.isRedelivery = true
            let taken = deliver(m)
            m.isRedelivery = false
            if taken { queued.removeAll { $0 === m } } else { m.setState(.queued) }
        }
    }

    // MARK: - offers

    private func vote(_ m: ServerMessage, by voter: TtProcID, _ vote: TtState) {
        guard m.messageClass == .offer, [.accepted, .rejected, .abstained].contains(vote),
              m.isProcessed(by: voter.key) else { return }
        m.root.addVoter(voter, vote: vote)
        m.root.votesPending -= 1
        countBallots(m, last: voter)
    }

    private func countBallots(_ m: ServerMessage, last voter: TtProcID?) {
        guard m.messageClass == .offer, m.root.votesPending <= 0 else { return }
        changeState(m.root, by: voter, to: .returned)
    }

    // MARK: - observation

    public struct Statistics: Sendable {
        public var processes = 0, patterns = 0, queued = 0
    }

    public var statistics: Statistics {
        locked {
            Statistics(processes: processes.count, patterns: processes.values.reduce(0) { $0 + $1.patterns.count },
                       queued: queued.count)
        }
    }
}
