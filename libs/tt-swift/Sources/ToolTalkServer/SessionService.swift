// The session's RPC program (slib/mp_rpc_implement.C, mp_rpc_server.C) and
// the session itself: address, authority entry, rpcbind registration and
// advertisement (slib/mp_s_session.C).

import Foundation
import ToolTalkCore

final class SessionService: @unchecked Sendable {
    let router: SessionRouter
    let authLevel: TtAuthLevel
    let cookie: String
    let program: UInt32

    init(router: SessionRouter, authLevel: TtAuthLevel, cookie: String, program: UInt32) {
        self.router = router
        self.authLevel = authLevel
        self.cookie = cookie
        self.program = program
    }

    /// Serves one client connection until it ends.
    func serve(_ socket: StreamSocket) {
        while let record = try? RPCRecord.read(from: socket) {
            guard let call = try? RPCCall.parse(record) else { break }
            do {
                let reply = try handle(call, on: socket)
                if let reply { try socket.writeRecord(reply) }
            } catch is XDRError {
                guard (try? socket.writeRecord(RPCReply.accepted(xid: call.xid, status: .garbageArguments))) != nil else { break }
            } catch { break }
        }
        socket.close()
    }

    private func handle(_ call: RPCCall, on socket: StreamSocket) throws -> [UInt8]? {
        guard call.program == program else { return RPCReply.accepted(xid: call.xid, status: .programUnavailable) }
        guard (1...UInt32(TtProtocol.rpcVersion)).contains(call.version) else {
            return RPCReply.accepted(xid: call.xid, status: .programMismatch, low: 1, high: UInt32(TtProtocol.rpcVersion))
        }
        let version = Int32(call.version)
        var r = XDRReader(Array(call.arguments), version: version)
        switch (RPCAuthFlavor(rawValue: call.credentialFlavor), authLevel) {
        case (.unix, .iceAuth), (.short, .iceAuth), (.unix, .des), (.short, .des):
            return RPCReply.authError(xid: call.xid, .tooWeak)
        case (.unix, .unix):
            guard call.unixUID == UInt32(geteuid()) else { return RPCReply.authError(xid: call.xid, .badCredential) }
        case (_, .iceAuth):
            guard let sent = try? r.ttBytes(), Self.equal(sent, Array(cookie.utf8)) else {
                return RPCReply.authError(xid: call.xid, .badCredential)
            }
        case (_, .unix):
            return RPCReply.authError(xid: call.xid, .tooWeak)
        default: break
        }
        guard let procedure = TtProcedure(rawValue: call.procedure), procedure != .messageRead2 else {
            return RPCReply.accepted(xid: call.xid, status: .procedureUnavailable)
        }

        if procedure == .setFdChannel {
            // The client accepts only after it has our answer.
            let procid = try procid(&r), port = try r.int(), token = try r.ttString()
            let known = router.locked { router.process(procid, create: true, version: version) != nil }
            try socket.writeRecord(RPCReply.success(xid: call.xid, results: status(known ? .ok : .errProcid, version)))
            if known, let id = procid.id, let channelPort = UInt16(exactly: port),
               let channel = try? StreamSocket.connectTCP(host: procid.hostAddress.orEmpty, port: channelPort) {
                router.attach(channel, to: id, startToken: token)
            }
            return nil
        }
        guard let results = try perform(procedure, &r, version) else { return nil }
        return RPCReply.success(xid: call.xid, results: results)
    }

    /// Compares without leaking the position of the first difference.
    private static func equal(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private func status(_ s: TtStatus, _ version: Int32) -> [UInt8] { encoded(version) { $0.enum(s) } }

    private func encoded(_ version: Int32, _ body: (inout XDRWriter) -> Void) -> [UInt8] {
        var w = XDRWriter(version: version)
        body(&w)
        return w.bytes
    }

    private func procid(_ r: inout XDRReader) throws -> TtProcID {
        try r.pointer { try TtProcID.decode(from: &$0) } ?? TtProcID(id: nil)
    }

    private func message(_ r: inout XDRReader) throws -> ServerMessage {
        let session = router.session
        let m = ServerMessage()
        guard try r.pointer({ try m.decode(from: &$0, defaultSession: session) }) != nil else {
            throw XDRError("null message")
        }
        return m
    }

    /// Performs a call; nil means it is one that gets no reply. Arguments
    /// are decoded and results encoded outside the router's lock.
    private func perform(_ procedure: TtProcedure, _ r: inout XDRReader, _ version: Int32) throws -> [UInt8]? {
        func asProcess(_ id: TtProcID, _ body: (ServerProcess) -> TtStatus) -> [UInt8] {
            let result = router.locked { () -> TtStatus in
                guard let p = router.process(id, create: true, version: version) else { return .errProcid }
                return body(p)
            }
            return status(result, version)
        }
        func result(_ value: TtRPCResult) -> [UInt8] { encoded(version) { value.encode(to: &$0) } }

        switch procedure {
        case .null: return []

        case .verifySession:
            return encoded(version) { $0.ttString(version == 1 ? router.session.id : router.session.processTreeID) }

        case .allocProcidKey:
            let key = router.locked { router.allocateKey() }
            return encoded(version) { $0.ttString(key) }

        case .dispatch, .dispatchWithContext:
            let m = try message(&r)
            let (outcome, info) = router.locked { () -> (TtStatus, TtQueuedMessageInfo?) in
                router.dispatch(m)
                let info = router.queueInfo(for: m)
                // Lets the sender drop us from the file's session list.
                let stale = m.currentScope != .session && !router.isInFileScope(m.file)
                router.deliverToObserversAndHandlers(m)
                return (stale ? .errFile : .ok, info)
            }
            return encoded(version) { w in
                w.enum(outcome)
                w.pointer(info) { $1.encode(to: &$0) }
            }

        case .dispatch2, .dispatch2WithContext, .hDispatch:
            let m = try message(&r)
            router.locked {
                router.dispatch(m)
                router.deliverToObserversAndHandlers(m)
            }
            return nil

        case .dispatchOnExit:
            let m = try message(&r)
            let outcome = router.locked { () -> TtStatus in
                guard let p = router.process(m.sender, create: false) else { return .errProcid }
                p.onExitMessages.append(m)
                return .ok
            }
            return encoded(version) { $0.enum(outcome); $0.int(1) }

        case .updateMessage, .updateMessage2:
            let state: TtState = try r.enum()
            let m = try message(&r)
            let outcome = router.locked { () -> TtStatus in
                // Nothing names the caller; it follows from the message.
                var caller = m.handler
                if caller == nil, m.messageClass == .offer {
                    switch state {
                    case .rejected: caller = m.rejecters.last
                    case .accepted: caller = m.accepters.last
                    case .abstained: caller = m.abstainers.last
                    default: break
                    }
                }
                guard let p = router.process(caller, create: false) else { return .errProcid }
                // An observer answering its start message is no handler.
                if m.flags.contains(.observer) { m.setHandler(nil) }
                router.update(m, to: state, by: p)
                return .ok
            }
            return procedure == .updateMessage ? status(outcome, version) : nil

        case .hUpdateMessage:
            let state: TtState = try r.enum()
            let m = try message(&r)
            router.locked { router.remoteUpdate(m, state) }
            return nil

        case .nextMessage:
            let id = try procid(&r)
            // The message is encoded under the lock: another thread may
            // change its state as soon as it is released.
            return router.locked {
                encoded(version) { w in
                    guard let p = router.process(id, create: false) else { w.int(1); w.int(1); return }
                    let (m, clear) = router.nextMessage(for: p)
                    w.pointer(m.map { [$0] }) { $0.list($1) { $1.encodeForDelivery(to: &$0) } }
                    w.bool(clear)
                }
            }

        case .joinSession:
            let id = try procid(&r)
            return asProcess(id) { router.joinSession($0) }
        case .quitSession:
            let id = try procid(&r)
            return asProcess(id) { router.quitSession($0) }
        case .joinFile, .quitFile:
            let id = try procid(&r), path = try r.ttString().orEmpty
            return asProcess(id) { procedure == .joinFile ? router.joinFile(path, $0) : router.quitFile(path, $0) }
        case .joinContext, .quitContext:
            let id = try procid(&r)
            guard let context = try r.pointer({ try TtMessageContext.decode(from: &$0) }) else { throw XDRError("null context") }
            return asProcess(id) { router.changeContext(context, of: $0, join: procedure == .joinContext) }

        case .addPattern, .addPatternWithContext:
            if procedure == .addPatternWithContext { r.version = max(version, TtProtocol.contextsXDRVersion) }
            let id = try procid(&r)
            guard let pattern = try r.pointer({ try TtPattern.decode(from: &$0) }) else { throw XDRError("null pattern") }
            return asProcess(id) { router.add(ServerPattern(pattern, owner: $0), to: $0) }
        case .deletePattern:
            let id = try procid(&r), pattern = try r.ttString().orEmpty
            return asProcess(id) { router.removePattern(pattern, from: $0) }

        case .declarePtype, .undeclarePtype, .existsPtype, .unblockPtype:
            let id = try procid(&r), ptid = try r.ttString().orEmpty
            return asProcess(id) { p in
                switch procedure {
                case .declarePtype: return router.declarePtype(ptid, p)
                case .undeclarePtype: return router.undeclarePtype(ptid, p)
                default:
                    guard router.types.ptypes[ptid] != nil else { return .errPtype }
                    if procedure == .unblockPtype { router.ptypeReplied(ptid) }
                    return .ok
                }
            }

        case .closeProcid:
            let id = try procid(&r)
            let outcome = router.locked { () -> TtStatus in
                guard let p = router.process(id, create: false) else { return .errProcid }
                router.close(p)
                return .ok
            }
            return status(outcome, version)

        case .loadTypes:
            let data = try r.ttBytes() ?? []
            guard let database = try? TtTypeDatabase.decode(data) else { return status(.errDBConsist, version) }
            router.install(database, merging: true)
            return status(.ok, version)

        case .setProperty, .addProperty, .getProperty, .propertyCount, .propertyName, .propertyNamesCount:
            let name = try r.ttString().orEmpty, value = try r.ttBytes(), number = try r.int()
            switch procedure {
            case .setProperty, .addProperty:
                router.locked { router.setProperty(name, value, append: procedure == .addProperty) }
                return status(.ok, version)
            case .getProperty: return result(router.locked { router.property(name, at: number) })
            case .propertyCount: return result(router.locked { router.propertyCount(name) })
            case .propertyName: return result(router.locked { router.propertyName(at: number) })
            default: return result(.init(integer: Int32(router.locked { router.properties.count })))
            }

        case .otypeDerivedsCount, .otypeDerived, .otypeBase, .otypeIsDerived, .otypeOsigCount, .otypeHsigCount,
             .otypeOsigOp, .otypeHsigOp, .otypeOsigArgsCount, .otypeHsigArgsCount, .otypeOsigArgMode,
             .otypeHsigArgMode, .otypeOsigArgType, .otypeHsigArgType:
            let derived = try r.ttString().orEmpty, base = try r.ttString().orEmpty
            let num = try r.int(), num2 = try r.int()
            return result(router.locked { router.otypeQuery(procedure, derived: derived, base: base, num, num2) })

        case .setFdChannel, .messageRead2: return nil // handled before
        }
    }
}

/// A running ToolTalk session.
public final class ToolTalkSession: @unchecked Sendable {
    public enum Scope: Sendable {
        case x11(display: String)
        case processTree
    }

    public let address: String
    public let router: SessionRouter
    private let service: SessionService
    private let listener: ListeningSocket
    private let parsed: TtSessionAddress
    private let desktop: X11Desktop?
    private let typePaths: [String]
    private var report: @Sendable (String) -> Void = { _ in }

    /// Starts listening and advertises the address. Throws
    /// `TtStatus.errSession` when a live session owns the display already.
    public init(scope: Scope, authLevel: TtAuthLevel = .iceAuth, typePaths: [String] = TtTypeDatabase.searchPaths()) throws {
        self.typePaths = typePaths
        let listener = try ListeningSocket.tcp()
        self.listener = listener

        func prepare() throws -> (TtSessionAddress, String) {
            let version = UInt32(TtProtocol.rpcVersion)
            let program = try Portmapper.registerTransient(version: version, port: listener.port)
            let parsed = TtSessionAddress(pid: Int(getpid()), program: program, authLevel: authLevel,
                                          uid: UInt32(getuid()), host: LocalHost.address)
            let cookie = TtAuthority.generateCookie()
            do {
                if authLevel == .iceAuth { try TtAuthority.store(cookie: cookie, networkID: parsed.authNetworkID) }
            } catch {
                Portmapper.unset(program: program, version: version)
                Portmapper.unset(program: program, version: 1)
                throw error
            }
            return (parsed, cookie)
        }

        let cookie: String
        var id: String
        switch scope {
        case .x11(let display):
            let desktop = try X11Desktop(display: display)
            self.desktop = desktop
            // Testing for a session and claiming the display is one step.
            (parsed, cookie) = try desktop.withGrab {
                if let other = desktop.advertisedSession(), Self.isAlive(other) { throw TtStatus.errSession }
                let prepared = try prepare()
                try desktop.setProperty(TtProtocol.cdeXatomName, prepared.0.string)
                try desktop.setProperty(TtProtocol.xatomName, prepared.0.string)
                return prepared
            }
            id = TtSessionNaming.xSessionID(display: display) ?? "X \(display)"
        case .processTree:
            desktop = nil
            (parsed, cookie) = try prepare()
            id = ""
        }
        address = parsed.string
        if id.isEmpty { id = "P " + address }
        router = SessionRouter(session: TtSessionRef(id: id, address: address))
        if case .x11(let display) = scope { router.display = display }
        service = SessionService(router: router, authLevel: authLevel, cookie: cookie, program: parsed.program)
    }

    /// Does anything answer at that address?
    public static func isAlive(_ address: String) -> Bool {
        guard let connection = try? RPCConnection.session(at: address) else { return false }
        defer { connection.close() }
        return (try? connection.call(.verifySession)) != nil
    }

    /// Loads the types and starts serving; returns at once.
    public func start(report: @escaping @Sendable (String) -> Void = { _ in }) {
        self.report = report
        reloadTypes()
        router.typesChanged = { [weak self] in self?.reloadTypes() }
        router.registerSelf(typePaths: typePaths)
        let listener = listener, service = service
        let acceptor = Thread {
            while let client = listener.accept() {
                client.setNoDelay()
                let worker = Thread { service.serve(client) }
                worker.stackSize = 512 << 10
                worker.start()
            }
        }
        acceptor.start()
    }

    public func reloadTypes() {
        router.install(TtTypeDatabase.load(paths: typePaths, report: report), merging: false)
    }

    /// Runs `body` when the X server goes away.
    public func onDesktopExit(_ body: @escaping @Sendable () -> Void) {
        guard let desktop else { return }
        let watcher = Thread {
            desktop.waitForServerExit()
            body()
        }
        watcher.stackSize = 256 << 10
        watcher.start()
    }

    /// Withdraws the registration and the authority entry.
    public func stop() {
        listener.shutdown()
        Portmapper.unset(program: parsed.program, version: UInt32(TtProtocol.rpcVersion))
        Portmapper.unset(program: parsed.program, version: 1)
        if parsed.authLevel == .iceAuth { TtAuthority.remove(networkID: parsed.authNetworkID) }
    }
}
