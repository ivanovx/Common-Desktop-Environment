// A session as seen by a client (lib/mp/mp_session.C, mp_c_session.C).

import Foundation
import ToolTalkCore

public final class ClientSession: @unchecked Sendable {
    private let lock = NSRecursiveLock()
    private var currentID: String
    private var currentAddress: String?
    private let display: String?
    private var connection: RPCConnection?
    /// Every id this session was asked for by.
    private var aliases: Set<String>

    /// The id as applications see it.
    public var id: String { lock.withLock { currentID } }
    public var address: String? { lock.withLock { currentAddress } }
    var ref: TtSessionRef { lock.withLock { TtSessionRef(id: currentID, address: currentAddress) } }
    var processTreeID: String { ref.processTreeID }

    /// `_prepend_P_to_sessid`.
    static func normalized(_ id: String) -> String {
        guard let first = id.first, first != "P", first != "X" else { return id }
        return "P " + id
    }

    /// nil names the initial session: `$TT_SESSION`, else the display's.
    init(id requested: String?) throws {
        if let requested, !requested.isEmpty {
            let id = Self.normalized(requested)
            currentID = id
            if id.hasPrefix("X") {
                let fields = id.split(separator: " ")
                guard fields.count == 3 else { throw TtStatus.errSession }
                display = (fields[1] == LocalHost.address ? "" : String(fields[1])) + ":" + fields[2]
            } else {
                display = nil
                currentAddress = String(id.dropFirst(2))
            }
        } else if let address = TtSessionDiscovery.environmentAddress() {
            currentID = "P " + address
            currentAddress = address
            display = nil
        } else if let name = ProcessInfo.processInfo.environment["DISPLAY"], !name.isEmpty {
            display = name
            currentID = TtSessionNaming.xSessionID(display: name) ?? "X \(name)"
        } else {
            throw TtStatus.errNoMP
        }
        aliases = [currentID]
    }

    /// For the database server's garbage collection: does the session
    /// still run? Only "no session" counts as dead, not a refusal.
    public static func isAlive(_ id: String) -> Bool {
        guard let session = try? ClientSession(id: id) else { return false }
        do {
            try session.open(starting: false)
            session.lock.withLock {
                session.connection?.close()
                session.connection = nil
            }
            return true
        } catch TtStatus.errNoMP {
            return false
        } catch {
            return true
        }
    }

    func has(id: String) -> Bool { lock.withLock { aliases.contains(id) || ref.has(id: id) } }

    // MARK: - connecting

    /// Connects; for a display without a session, starts one (`c_init`).
    func open(starting: Bool = true) throws {
        lock.lock()
        defer { lock.unlock() }
        if connection != nil { return }
        guard let display else {
            guard let address = currentAddress else { throw TtStatus.errNoMP }
            return try attach(address)
        }
        for attempt in 0..<10 {
            do {
                guard let address = TtSessionDiscovery.address(display: display) else { throw TtStatus.errNoMP }
                return try attach(address)
            } catch TtStatus.errNoMP {
                guard starting else { throw TtStatus.errNoMP }
            }
            if attempt > 0 {
                sleep(1)
            } else {
                switch Self.startServer(display: display) {
                case 0: break
                case 1, 2: sleep(2) // somebody else is starting one
                default: throw TtStatus.errNoMP
                }
            }
        }
        throw TtStatus.errNoMP
    }

    private func attach(_ address: String) throws {
        do {
            let new = try RPCConnection.session(at: address)
            var reply = try new.call(.verifySession)
            if let name = try reply.ttString(), !name.isEmpty { currentID = name; aliases.insert(name) }
            currentAddress = address
            connection = new
        } catch let status as TtStatus {
            switch status {
            case .errNoMP, .errAccess, .errVersionMismatch: throw status
            case _ where (TtStatus.authFileAccess.rawValue...TtStatus.authFileWrite.rawValue).contains(status.rawValue):
                throw TtStatus.errAuthorization
            default: throw status
            }
        } catch { throw TtStatus.errNoMP }
    }

    private static func startServer(display: String) -> Int32 {
        let env = ProcessInfo.processInfo.environment
        if let command = env["TTSESSION_CMD"] ?? env["SUN_TTSESSION_CMD"], !command.isEmpty {
            guard let pid = ChildProcess.spawn(["/bin/sh", "-c", "\(command) -d \"$0\"", display]) else { return 127 }
            return ChildProcess.wait(pid)
        }
        guard let pid = ChildProcess.spawn(["ttsession", "-s", "-d", display], searchPath: true) else { return 127 }
        return ChildProcess.wait(pid)
    }

    func close() {
        lock.lock()
        defer { lock.unlock() }
        connection?.close()
        connection = nil
    }

    // MARK: - calls

    /// Runs outside `lock`: the connection serialises calls by itself.
    private func withConnection<T>(_ body: (RPCConnection) throws -> T) throws -> T {
        let live = lock.withLock { connection }
        guard let live else { throw TtStatus.errNoMP }
        do { return try body(live) } catch let status as TtStatus { throw status } catch {
            // The session is gone; its procids went with it.
            lock.withLock { if connection === live { connection = nil } }
            throw TtStatus.errNoMP
        }
    }

    var isAlive: Bool { lock.withLock { connection != nil } }

    func call<T>(_ procedure: TtProcedure, _ body: (inout XDRWriter) -> Void = { _ in },
                 reply: (inout XDRReader) throws -> T) throws -> T {
        try withConnection {
            var r = try $0.call(procedure, body)
            return try reply(&r)
        }
    }

    func status(_ procedure: TtProcedure, _ body: (inout XDRWriter) -> Void) throws -> TtStatus {
        try withConnection { try $0.status(procedure, body) }
    }

    func send(oneWay procedure: TtProcedure, _ body: (inout XDRWriter) -> Void) throws {
        try withConnection { try $0.send(oneWay: procedure, body) }
    }

    /// Session properties and otype queries answer a `_Tt_rpc_result`.
    func query(_ procedure: TtProcedure, _ body: (inout XDRWriter) -> Void) throws -> TtRPCResult {
        let result = try call(procedure, body) { try TtRPCResult.decode(from: &$0) }
        guard !result.status.isError else { throw result.status }
        return result
    }
}

extension TtStatus {
    /// Errors are thrown; success and warnings come back as values.
    @discardableResult
    func orThrow() throws -> TtStatus {
        if isError { throw self }
        return self
    }
}
