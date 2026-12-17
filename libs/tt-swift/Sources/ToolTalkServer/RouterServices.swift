// Router parts beside message flow: ptypes and their launching
// (slib/mp_ptype.C), the type tables, other sessions, session properties and
// the session as a client of itself (slib/mp_self_procid.C).
// Everything here runs with the router locked unless noted.

import Foundation
import ToolTalkCore

extension SessionRouter {
    // MARK: - ptypes

    private func runtime(of ptid: String) -> PtypeRuntime {
        if let known = ptypeRuntime[ptid] { return known }
        let new = PtypeRuntime()
        ptypeRuntime[ptid] = new
        return new
    }

    func start(_ m: ServerMessage) -> TtStatus {
        let ptid = m.currentPtype
        guard types.ptypes[ptid] != nil else { return .errPtype }
        let state = runtime(of: ptid)
        state.queue.append(m)
        if !state.launching, state.queue.count == 1 {
            let status = launch(ptid, for: m)
            guard status == .ok else {
                state.queue.removeFirst()
                return status
            }
        }
        redeliverToObservers(m)
        return .ok
    }

    /// Starts one instance. Messages for the ptype wait in its queue, so a
    /// burst of them does not start it more than once.
    private func launch(_ ptid: String, for m: ServerMessage) -> TtStatus {
        guard let command = types.ptypes[ptid]?.property("start") else { return .errPtype }
        var environment: [String: String] = [:]
        if let file = m.file, !file.isEmpty {
            environment[TtProtocol.cdeFileHint] = ttLocalPath(fromNetwork: file)
            environment[TtProtocol.fileHint] = ttLocalPath(fromNetwork: file)
        }
        for name in [TtProtocol.cdeStartToken, TtProtocol.startToken] { environment[name] = ptid }
        for name in [TtProtocol.cdeXatomName, TtProtocol.xatomName] { environment[name] = address }
        for name in [TtProtocol.cdeStartSID, TtProtocol.startSID] { environment[name] = session.id.orEmpty }
        if let display { environment["DISPLAY"] = display }
        for context in m.contexts where context.isEnvironmentEntry {
            environment[context.environmentName] = context.stringRepresentation
        }
        guard let pid = ChildProcess.spawn(["/bin/sh", "-c", command], adding: environment) else { return .errInternal }
        let state = runtime(of: ptid)
        state.launching = true
        state.pid = pid
        ChildProcess.onExit(of: pid) { [weak self] _ in
            self?.locked {
                guard let self else { return }
                let state = self.runtime(of: ptid)
                // It ended before answering its start message.
                if state.launching, state.pid == pid { self.launchFailed(ptid) }
            }
        }
        return .ok
    }

    /// The launched client connected and sent back its start token.
    func ptypeStarted(_ ptid: String, by p: ServerProcess) {
        let state = runtime(of: ptid)
        guard !state.queue.isEmpty else { return }
        let m = state.queue.removeFirst()
        state.startMessage = m
        if m.isHandlerCopy { m.setHandler(p.procid) }
        m.setStartMessage(true)
        if add(m, to: p) { state.startMessage = nil } else { launchFailed(ptid) }
    }

    /// The instance has registered its patterns: hand out what waits.
    func ptypeReplied(_ ptid: String) {
        let state = runtime(of: ptid)
        guard state.launching else { return }
        state.startMessage = nil
        state.launching = false
        while let m = state.queue.first {
            m.setState(.sent)
            if deliver(m) {
                state.queue.removeAll { $0 === m }
            } else if state.queue.first === m {
                // Nobody takes it without another start.
                if launch(ptid, for: m) != .ok { launchFailed(ptid) }
                return
            }
        }
    }

    /// Fails everything waiting instead of starting a broken program again.
    private func launchFailed(_ ptid: String) {
        let state = runtime(of: ptid)
        let waiting = (state.startMessage.map { [$0] } ?? []) + state.queue
        state.startMessage = nil
        state.queue = []
        state.launching = false
        for m in waiting { fail(m, .errPtypeStart) }
    }

    func declarePtype(_ ptid: String, _ p: ServerProcess) -> TtStatus {
        guard let ptype = types.ptypes[ptid] else { return .errPtype }
        for s in (ptype.handleSignatures ?? []) + (ptype.observeSignatures ?? []) {
            let status = add(ServerPattern(signature: s, ptype: ptid, id: newPatternID(), owner: p), to: p)
            guard status == .ok else { return status }
        }
        p.declaredPtypes.append(ptid)
        patternAdded()
        return .ok
    }

    func undeclarePtype(_ ptid: String, _ p: ServerProcess) -> TtStatus {
        guard types.ptypes[ptid] != nil else { return .errPtype }
        for pattern in p.patterns where pattern.generatingPtype == ptid { unindex(pattern) }
        p.patterns.removeAll { $0.generatingPtype == ptid }
        p.declaredPtypes.removeAll { $0 == ptid }
        return .ok
    }

    // MARK: - types

    /// Replaces (or, for tt_session_types_load, extends) the type tables.
    /// Takes the lock itself.
    public func install(_ database: TtTypeDatabase, merging: Bool) {
        locked {
            if merging { types.merge(database) } else { types = database }
            signaturesByOp = [:]
            children = [:]
            func index(_ signatures: [TtSignature]) {
                for s in signatures { signaturesByOp[s.op.orEmpty, default: []].append(s) }
            }
            for id in types.ptypeOrder {
                guard let p = types.ptypes[id] else { continue }
                index((p.handleSignatures ?? []) + (p.observeSignatures ?? []))
            }
            for id in types.otypeOrder {
                guard let o = types.otypes[id] else { continue }
                index((o.handleSignatures ?? []) + (o.observeSignatures ?? []))
                if let parent = o.ancestors?.first { children[parent.orEmpty, default: []].append(id) }
            }
        }
    }

    /// TT_RPC_OTYPE_*: queries about one signature of an otype.
    func otypeQuery(_ procedure: TtProcedure, derived: String, base: String, _ num: Int32, _ num2: Int32) -> TtRPCResult {
        switch procedure {
        case .otypeBase:
            guard let otype = types.otypes[derived] else { return .init(status: .errOtype, string: nil) }
            return .init(string: otype.ancestors?.first ?? nil)
        case .otypeIsDerived:
            var current = derived, seen: Set<String> = []
            guard current == base || types.otypes[current] != nil else { return .init(status: .errOtype) }
            while current != base {
                guard seen.insert(current).inserted, let parent = types.otypes[current]?.ancestors?.first?.orEmpty,
                      !parent.isEmpty else { return .init(integer: 0) }
                current = parent
            }
            return .init(integer: 1)
        default: break
        }
        guard let otype = types.otypes[base] else { return .init(status: .errOtype) }
        let below = children[base] ?? []
        let isHandler = [.otypeHsigCount, .otypeHsigOp, .otypeHsigArgsCount, .otypeHsigArgMode, .otypeHsigArgType]
            .contains(procedure)
        let signatures = (isHandler ? otype.handleSignatures : otype.observeSignatures) ?? []
        switch procedure {
        case .otypeDerivedsCount: return .init(integer: Int32(below.count))
        case .otypeDerived:
            if num == Int32(below.count) { return .init(string: nil) }
            guard let id = below[safe: num] else { return .init(status: .errNum) }
            return .init(string: id)
        case .otypeOsigCount, .otypeHsigCount: return .init(integer: Int32(signatures.count))
        default: break
        }
        guard let s = signatures[safe: num] else { return .init(status: .errNum) }
        let args = s.args ?? []
        switch procedure {
        case .otypeOsigOp, .otypeHsigOp: return .init(string: s.op)
        case .otypeOsigArgsCount, .otypeHsigArgsCount: return .init(integer: Int32(args.count))
        default: break
        }
        guard let arg = args[safe: num2] else { return .init(status: .errNum) }
        if procedure == .otypeOsigArgMode || procedure == .otypeHsigArgMode { return .init(integer: arg.mode.rawValue) }
        return .init(string: arg.type)
    }

    // MARK: - other sessions

    /// On `remoteQueue` only.
    private func remote(_ target: String) throws -> RPCConnection {
        if let known = remoteConnections[target] { return known }
        let new = try RPCConnection.session(at: target)
        remoteConnections[target] = new
        return new
    }

    /// On `remoteQueue` only. A dead cached connection is replaced once.
    private func sendRemote(_ target: String, _ procedure: TtProcedure, _ body: (inout XDRWriter) -> Void) throws {
        do {
            try remote(target).send(oneWay: procedure, body)
        } catch {
            guard remoteConnections.removeValue(forKey: target) != nil else { throw error }
            try remote(target).send(oneWay: procedure, body)
        }
    }

    func reportToRemote(_ m: ServerMessage) {
        guard let target = m.session?.address else { return }
        let state = m.currentState, snapshot = TtMessage(copying: m)
        remoteQueue.async { [self] in
            try? sendRemote(target, .hUpdateMessage) { w in
                w.enum(state)
                w.pointer(snapshot) { $1.encode(to: &$0, guards: $1.fullGuards, updateMode: false) }
            }
        }
    }

    /// Passes responsibility for a file-scoped message to the first session
    /// that can be reached; failing that, the disposition applies here.
    func delegate(_ m: ServerMessage, to sessions: [String]) {
        let snapshot = TtMessage(copying: m)
        remoteQueue.async { [self] in
            var rest = sessions[...]
            while let next = rest.popFirst() {
                let target = next.hasPrefix("P ") ? String(next.dropFirst(2)) : next
                snapshot.rsessions = Array(rest)
                snapshot.guardField(.rsessions, !rest.isEmpty)
                let sent: Void? = try? sendRemote(target, .hDispatch) { w in
                    w.pointer(snapshot) { $1.encode(to: &$0, guards: $1.fullGuards, updateMode: false) }
                }
                if sent != nil { return }
            }
            locked {
                if m.flags.contains(.isRemote) { fail(m, .errNoMatch) } else { performDisposition(m) }
            }
        }
    }

    /// TT_RPC_HUPDATE_MSG: news about a request we passed on.
    func remoteUpdate(_ m: ServerMessage, _ state: TtState) {
        guard let sender = process(m.sender, create: false) else { return }
        if state == .failed, m.status == TtStatus.errNoMatch.rawValue, m.handler == nil {
            // No session had a handler. Try here once more, then dispose.
            m.setState(.sent)
            m.setStatus(.ok)
            if m.session?.address == address { m.flags.remove(.isRemote) }
            changeState(m, by: nil, to: .rejected)
        } else {
            m.setState(state)
            add(m, to: sender)
        }
    }

    // MARK: - session properties

    func setProperty(_ name: String, _ value: [UInt8]?, append: Bool) {
        if let i = properties.firstIndex(where: { $0.name == name }) {
            if append { properties[i].values.append(value) } else { properties[i].values = [value] }
        } else {
            properties.append((name, [value]))
        }
    }

    func property(_ name: String, at index: Int32) -> TtRPCResult {
        guard let entry = properties.first(where: { $0.name == name }) else { return .init(status: .errPropName) }
        guard let value = entry.values[safe: index] else { return .init(status: .errNum) }
        return .init(bytes: value)
    }

    func propertyCount(_ name: String) -> TtRPCResult {
        guard let entry = properties.first(where: { $0.name == name }) else { return .init(status: .errPropName) }
        return .init(integer: Int32(entry.values.count))
    }

    func propertyName(at index: Int32) -> TtRPCResult {
        guard let entry = properties[safe: index] else { return .init(status: .errNum) }
        return .init(string: entry.name)
    }

    // MARK: - the session as its own client

    /// Registers the session's own patterns. Takes the lock itself.
    public func registerSelf(typePaths: [String]) {
        locked {
            let procid = TtProcID(id: allocateKey() + " " + address, pid: getpid(), hostAddress: LocalHost.address)
            let p = ServerProcess(procid, version: TtProtocol.rpcVersion)
            p.isInternal = true
            p.isActive = true
            processes[p.id] = p

            var tracing = TtPattern(id: newPatternID())
            tracing.category = .handle
            tracing.classes = TtClass.request.bit
            tracing.scopes = TtScope.session.bit
            tracing.sessions = [address]
            tracing.ops = ["Session_Trace"]
            tracing.args = [TtArg(mode: .in, type: "string")]
            let traceHandler = ServerPattern(tracing, owner: p)
            traceHandler.callback = { [unowned self, unowned p] m in
                var script = m.args.first?.stringValue ?? ""
                if script.isEmpty, let file = m.file { script = ttLocalPath(fromNetwork: file) }
                trace.configure(script)
                update(m, to: .handled, by: p)
            }
            add(traceHandler, to: p)

            var saved = TtPattern(id: newPatternID())
            saved.category = .observe
            saved.classes = TtClass.notice.bit
            saved.scopes = TtScope.both.bit
            saved.sessions = [address]
            saved.files = typePaths.flatMap { [$0, LocalHost.name + ":" + $0] }
            saved.ops = ["Saved"]
            let savedObserver = ServerPattern(saved, owner: p)
            savedObserver.callback = { [unowned self] _ in
                if let typesChanged { DispatchQueue.global().async(execute: typesChanged) }
            }
            add(savedObserver, to: p)
        }
    }

    func runInternal(_ p: ServerProcess) {
        while let m = nextMessage(for: p).message {
            p.patterns.first { $0.id == m.patternID }?.callback?(m)
        }
    }
}
