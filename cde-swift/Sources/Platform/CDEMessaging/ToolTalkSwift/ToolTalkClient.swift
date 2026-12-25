// The ToolTalk client (lib/mp/mp_c_mp.C, lib/api/c/api_mp.C and
// api_default.C): sessions, procids and the defaults that new messages get.
//
// Any number of threads may use one client. `state` guards the tables and
// is never held while waiting for the session, so a slow call by one thread
// does not stop the others. Errors are thrown as `TtStatus`; warnings are
// returned.

import Foundation
import ToolTalkCore

public final class ToolTalkClient: @unchecked Sendable {
    public static let shared = ToolTalkClient()

    let state = NSRecursiveLock()
    private var sessions: [ClientSession] = []
    private var processes: [String: ClientProcess] = [:]
    private var initial: ClientSession?
    private var defaultSessionValue: ClientSession?
    private var defaultProcessValue: ClientProcess?
    var messages: [MessageKey: TtClientMessage] = [:]
    var patterns: [String: TtClientPattern] = [:]
    var specs: [String: ObjectSpec] = [:]
    private var messageCounter: Int32 = 0
    private var patternCounter: Int32 = 0
    public private(set) var isInitialized = false
    /// Each thread then has its own default session and procid.
    public private(set) var isMultithreaded = false
    /// Runs when the last procid is closed, before the tables are dropped.
    public var onShutdown: (() -> Void)?

    public init() {}

    func locked<T>(_ body: () throws -> T) rethrows -> T {
        state.lock()
        defer { state.unlock() }
        return try body()
    }

    // MARK: - threads

    private final class ThreadDefaults { var session: ClientSession?; var process: ClientProcess? }

    private var thread: ThreadDefaults {
        let key = "ToolTalk.\(UInt(bitPattern: ObjectIdentifier(self).hashValue))"
        if let known = Thread.current.threadDictionary[key] as? ThreadDefaults { return known }
        let new = ThreadDefaults()
        Thread.current.threadDictionary[key] = new
        return new
    }

    /// `tt_feature_required(TT_FEATURE_MULTITHREADED)`: before any other call.
    public func requireMultithreading() throws {
        try locked {
            if isMultithreaded { return }
            guard !isInitialized else { throw TtStatus.errTooLate }
            isMultithreaded = true
            isInitialized = true
        }
    }

    // MARK: - the current procid and session

    /// The procid calls are made for; what `_Tt_audit::entry` insists on.
    public func process() throws -> ClientProcess {
        try locked {
            guard isInitialized else { throw TtStatus.errNoMP }
            let mine = isMultithreaded ? thread.process : nil
            guard let process = mine ?? defaultProcessValue else { throw TtStatus.errProcid }
            return process
        }
    }

    /// From its first use on a procid is bound to its session.
    func committed() throws -> (ClientProcess, ClientSession) {
        let process = try process()
        return locked {
            process.isCommitted = true
            return (process, process.session)
        }
    }

    private func currentSession() -> ClientSession? {
        locked { (isMultithreaded ? thread.session : nil) ?? defaultSessionValue }
    }

    // MARK: - sessions

    /// `_Tt_mp::find_session`.
    func session(id: String, starting: Bool = false) throws -> ClientSession {
        guard !id.isEmpty else { throw TtStatus.errSession }
        let name = ClientSession.normalized(id)
        if let known = locked({ sessions.first { $0.has(id: name) && $0.isAlive } }) { return known }
        let new = try ClientSession(id: name)
        try new.open(starting: starting)
        return locked {
            sessions.removeAll { !$0.isAlive }
            if let other = sessions.first(where: { $0.has(id: new.id) }) { return other }
            sessions.append(new)
            return new
        }
    }

    private func openInitialSession() throws {
        if locked({ initial?.isAlive ?? false }) { return }
        let new = try ClientSession(id: nil)
        try new.open()
        locked {
            if initial?.isAlive ?? false { return }
            initial = new
            sessions.append(new)
            if !(defaultSessionValue?.isAlive ?? false) { defaultSessionValue = new }
        }
    }

    public func initialSession() throws -> String {
        try locked {
            guard isInitialized else { throw TtStatus.errNoMP }
            guard let initial else { throw TtStatus.errNoMP }
            return initial.id
        }
    }

    public func xSession(display: String) throws -> String {
        locked { isInitialized = true }
        guard let id = TtSessionNaming.xSessionID(display: display) else { throw TtStatus.errSession }
        return id
    }

    public func defaultSession() throws -> String {
        guard let session = locked({ defaultSessionValue }) else { throw TtStatus.errSession }
        return session.id
    }

    public func setDefaultSession(_ id: String) throws {
        locked { isInitialized = true }
        let session = try session(id: id, starting: true)
        locked { defaultSessionValue = session }
    }

    public func threadSession() throws -> String {
        guard let session = currentSession() else { throw TtStatus.errSession }
        return session.id
    }

    public func setThreadSession(_ id: String) throws {
        locked { isInitialized = true }
        let session = try session(id: id, starting: true)
        thread.session = session
    }

    @discardableResult
    public func joinSession(_ id: String) throws -> TtStatus {
        let process = try process()
        let name = ClientSession.normalized(id)
        let (old, bound) = locked { (process.session, process.isCommitted) }
        if !old.has(id: name) {
            guard !bound else { throw TtStatus.errSession }
            let new = try session(id: name, starting: true)
            locked { process.session = new }
            do { try process.openChannel() } catch {
                locked { process.session = old }
                throw TtStatus.errSession
            }
        }
        let (_, session) = try committed()
        return try session.status(.joinSession) { $0.procid(process) }.orThrow()
    }

    @discardableResult
    public func quitSession(_ id: String) throws -> TtStatus {
        let process = try process(), session = locked { process.session }
        guard session.has(id: ClientSession.normalized(id)) else { throw TtStatus.errSession }
        return try session.status(.quitSession) { $0.procid(process) }.orThrow()
    }

    // MARK: - procids

    /// `tt_open`: makes a new procid the default and returns its id.
    @discardableResult
    public func open() throws -> String {
        locked { isInitialized = true }
        do { try openInitialSession() } catch TtStatus.errNoMP {
            // Harmless when another session was made the default.
        }
        guard let session = currentSession() else { throw TtStatus.errNoMP }
        let env = ProcessInfo.processInfo.environment
        let names = [TtProtocol.cdeStartToken, TtProtocol.startToken]
        var token = names.lazy.compactMap { env[$0] }.first { !$0.isEmpty }
        if let address = TtSessionDiscovery.environmentAddress(), !session.has(id: "P " + address) { token = nil }
        // Started by ttsession to handle a message: the token says which
        // start this is, and is good only once.
        if token != nil { names.forEach { unsetenv($0) } }
        let process = try ClientProcess(session: session, startToken: token)
        locked {
            process.isCommitted = token != nil
            processes[process.id] = process
            defaultProcessValue = process
            if isMultithreaded { thread.process = process }
        }
        return process.id
    }

    /// `tt_close`: ends the current procid.
    public func close() throws {
        let process = try process()
        for file in locked({ process.joinedFiles }) { _ = try? quitNetworkFile(file, process) }
        let session = locked { process.session }
        _ = try? session.status(.closeProcid) { $0.procid(process) }
        let isLast = locked { () -> Bool in
            processes[process.id] = nil
            if defaultProcessValue === process { defaultProcessValue = nil }
            if isMultithreaded { thread.process = nil }
            if session !== initial, !processes.values.contains(where: { $0.session === session }) {
                sessions.removeAll { $0 === session }
                if session !== defaultSessionValue { session.close() }
            }
            return processes.isEmpty
        }
        if isLast { shutdown() }
    }

    private func shutdown() {
        onShutdown?()
        locked {
            sessions.forEach { $0.close() }
            sessions = []
            initial = nil
            defaultSessionValue = nil
            messages = [:]
            patterns = [:]
            specs = [:]
            isInitialized = false
            isMultithreaded = false
            thread.session = nil
        }
        TtDatabaseClient.disconnectAll()
    }

    public func defaultProcid() throws -> String { try process().id }

    public func setDefaultProcid(_ id: String) throws {
        try locked {
            guard let process = processes[id] else { throw TtStatus.errProcid }
            defaultProcessValue = process
        }
    }

    public func setThreadProcid(_ id: String) throws {
        try locked {
            guard let process = processes[id] else { throw TtStatus.errProcid }
            if isMultithreaded { thread.process = process } else { defaultProcessValue = process }
        }
    }

    public func session(ofProcid id: String) throws -> String {
        try locked {
            guard let process = processes[id] else { throw TtStatus.errProcid }
            return process.session.processTreeID
        }
    }

    /// Readable while messages are waiting for the current procid.
    public func fileDescriptor() throws -> Int32 {
        let (process, _) = try committed()
        guard let fd = process.fileDescriptor else { throw TtStatus.errNoMP }
        return fd
    }

    // MARK: - ptypes and contexts

    public func defaultPtype() throws -> String? { let p = try process(); return locked { p.defaultPtype } }
    public func setDefaultPtype(_ ptid: String?) throws { let p = try process(); locked { p.defaultPtype = ptid } }

    private func ptypeCall(_ procedure: TtProcedure, _ ptid: String) throws -> TtStatus {
        let (process, session) = try committed()
        return try session.status(procedure) { $0.procid(process); $0.ttString(ptid) }.orThrow()
    }

    @discardableResult
    public func declarePtype(_ ptid: String) throws -> TtStatus {
        let process = try process(), status = try ptypeCall(.declarePtype, ptid)
        locked {
            if status == .ok { process.declaredPtypes.append(ptid) }
            process.defaultPtype = ptid
        }
        return status
    }

    @discardableResult
    public func undeclarePtype(_ ptid: String) throws -> TtStatus {
        let process = try process(), status = try ptypeCall(.undeclarePtype, ptid)
        guard status == .ok else { return status }
        return try locked {
            guard process.declaredPtypes.contains(ptid) else { throw TtStatus.errPtype }
            process.declaredPtypes.removeAll { $0 == ptid }
            return .ok
        }
    }

    @discardableResult
    public func ptypeExists(_ ptid: String) throws -> TtStatus { try ptypeCall(.existsPtype, ptid) }

    @discardableResult
    func unblockPtype(_ ptid: String) throws -> TtStatus { try ptypeCall(.unblockPtype, ptid) }

    @discardableResult
    public func loadTypes(file: String) throws -> TtStatus {
        guard let data = FileManager.default.contents(atPath: file) else { throw TtStatus.errFile }
        let (_, session) = try committed()
        return try session.status(.loadTypes) { $0.ttBytes([UInt8](data)) }.orThrow()
    }

    @discardableResult
    public func joinContext(_ slot: String, _ value: TtArg.Value) throws -> TtStatus {
        try changeContext(.joinContext, slot, value)
    }

    @discardableResult
    public func quitContext(_ slot: String, _ value: TtArg.Value) throws -> TtStatus {
        try changeContext(.quitContext, slot, value)
    }

    private func changeContext(_ procedure: TtProcedure, _ slot: String, _ value: TtArg.Value) throws -> TtStatus {
        let context = TtMessageContext(slotName: try checkedSlotName(slot), value: contextArgument(value))
        let (process, session) = try committed()
        return try session.status(procedure) { w in
            w.procid(process)
            w.pointer(context) { $1.encode(to: &$0) }
        }.orThrow()
    }

    // MARK: - callbacks by type and opnum

    public enum TypeKind: Sendable { case ptype, otype }

    private func typeCallbacks(_ kind: TypeKind, _ type: String, _ opnum: Int32, create: Bool) throws -> TypeCallbacks? {
        let process = try process(), key = TypeCallbackKey(type: type, opnum: opnum)
        return locked {
            let known = kind == .ptype ? process.ptypeCallbacks[key] : process.otypeCallbacks[key]
            if known != nil || !create { return known }
            let new = TypeCallbacks()
            if kind == .ptype { process.ptypeCallbacks[key] = new } else { process.otypeCallbacks[key] = new }
            return new
        }
    }

    public func addCallback(_ kind: TypeKind, _ type: String, opnum: Int32, _ callback: @escaping TtMessageCallback) throws {
        let entry = try typeCallbacks(kind, type, opnum, create: true)
        locked { entry?.callbacks.append(callback) }
    }

    public func setPtypeUserData(_ ptype: String, opnum: Int32, _ data: Any?) throws {
        let entry = try typeCallbacks(.ptype, ptype, opnum, create: true)
        locked { entry?.userData = data }
    }

    /// Throws `.wrnNotFound` when nothing was registered for the pair.
    public func ptypeUserData(_ ptype: String, opnum: Int32) throws -> Any? {
        guard let entry = try typeCallbacks(.ptype, ptype, opnum, create: false) else { throw TtStatus.wrnNotFound }
        return locked { entry.userData }
    }

    func callbacks(_ kind: TypeKind, _ type: String?, _ opnum: Int32) -> [TtMessageCallback] {
        guard let type, !type.isEmpty, opnum != -1 else { return [] }
        return (try? typeCallbacks(kind, type, opnum, create: false))??.callbacks ?? []
    }

    // MARK: - session properties

    private func property(_ procedure: TtProcedure, session id: String, _ name: String,
                          _ value: [UInt8]?, _ number: Int32 = 0) throws -> TtRPCResult {
        let (_, session) = try committed()
        guard session.has(id: id) else { throw TtStatus.errPointer }
        guard number >= 0 else { throw TtStatus.errInvalid }
        return try session.query(procedure) { $0.ttString(name); $0.ttBytes(value); $0.int(number) }
    }

    private func changeProperty(_ procedure: TtProcedure, session id: String, _ name: String,
                                _ value: [UInt8]) throws -> TtStatus {
        let (_, session) = try committed()
        guard session.has(id: id) else { throw TtStatus.errPointer }
        guard !name.isEmpty else { throw TtStatus.errInvalid }
        return try session.status(procedure) { $0.ttString(name); $0.ttBytes(value); $0.int(0) }.orThrow()
    }

    public func sessionProperty(_ session: String, _ name: String, at index: Int) throws -> [UInt8] {
        guard !name.isEmpty, let index = Int32(exactly: index) else { throw TtStatus.errInvalid }
        return try property(.getProperty, session: session, name, nil, index).bytes ?? []
    }

    @discardableResult
    public func setSessionProperty(_ session: String, _ name: String, _ value: [UInt8]) throws -> TtStatus {
        try changeProperty(.setProperty, session: session, name, value)
    }

    @discardableResult
    public func addSessionProperty(_ session: String, _ name: String, _ value: [UInt8]) throws -> TtStatus {
        try changeProperty(.addProperty, session: session, name, value)
    }

    public func sessionPropertyCount(_ session: String, _ name: String) throws -> Int32 {
        guard !name.isEmpty else { throw TtStatus.errInvalid }
        return try property(.propertyCount, session: session, name, nil).integer
    }

    public func sessionPropertyName(_ session: String, at index: Int32) throws -> String {
        try property(.propertyName, session: session, "", nil, index).string ?? ""
    }

    public func sessionPropertyNamesCount(_ session: String) throws -> Int32 {
        try property(.propertyNamesCount, session: session, "", nil).integer
    }

    // MARK: - otypes

    func otypeQuery(_ procedure: TtProcedure, derived: String? = nil, base: String? = nil,
                    _ first: Int32 = 0, _ second: Int32 = 0) throws -> TtRPCResult {
        let process = try process(), session = locked { process.session }
        return try session.query(procedure) {
            $0.ttString(derived); $0.ttString(base); $0.int(first); $0.int(second)
        }
    }

    public func derivedOtypes(of otype: String) throws -> [String] {
        let count = try otypeQuery(.otypeDerivedsCount, base: otype).integer
        return try (0..<max(0, count)).map { try derivedOtype(of: otype, at: $0) }
    }

    public func derivedOtypesCount(of otype: String) throws -> Int32 { try otypeQuery(.otypeDerivedsCount, base: otype).integer }
    public func derivedOtype(of otype: String, at index: Int32) throws -> String {
        try otypeQuery(.otypeDerived, base: otype, index).string ?? ""
    }
    /// nil when the otype has no parent.
    public func baseOtype(of otype: String) throws -> String? { try otypeQuery(.otypeBase, derived: otype).string }
    public func isOtype(_ derived: String, derivedFrom base: String) throws -> Bool {
        do { return try otypeQuery(.otypeIsDerived, derived: derived, base: base).integer != 0 } catch { return false }
    }

    public enum SignatureKind: Sendable { case observe, handle }

    public func signatureCount(_ kind: SignatureKind, of otype: String) throws -> Int32 {
        try otypeQuery(kind == .observe ? .otypeOsigCount : .otypeHsigCount, base: otype).integer
    }
    public func signatureOp(_ kind: SignatureKind, of otype: String, _ sig: Int32) throws -> String {
        try otypeQuery(kind == .observe ? .otypeOsigOp : .otypeHsigOp, base: otype, sig).string ?? ""
    }
    public func signatureArgsCount(_ kind: SignatureKind, of otype: String, _ sig: Int32) throws -> Int32 {
        try otypeQuery(kind == .observe ? .otypeOsigArgsCount : .otypeHsigArgsCount, base: otype, sig).integer
    }
    public func signatureArgMode(_ kind: SignatureKind, of otype: String, _ sig: Int32, _ arg: Int32) throws -> TtMode {
        TtMode(rawValue: try otypeQuery(kind == .observe ? .otypeOsigArgMode : .otypeHsigArgMode, base: otype, sig, arg).integer)
    }
    public func signatureArgType(_ kind: SignatureKind, of otype: String, _ sig: Int32, _ arg: Int32) throws -> String {
        try otypeQuery(kind == .observe ? .otypeOsigArgType : .otypeHsigArgType, base: otype, sig, arg).string ?? ""
    }

    func validateOtype(_ otype: String) throws { _ = try otypeQuery(.otypeBase, derived: otype) }

    // MARK: - ids

    func nextMessageID() -> Int32 { locked { defer { messageCounter &+= 1 }; return messageCounter } }
    func nextPatternID() -> Int32 { locked { defer { patternCounter &+= 1 }; return patternCounter } }
}

extension XDRWriter {
    /// A procid argument, an object pointer on the wire.
    mutating func procid(_ process: ClientProcess) { pointer(process.ref) { $1.encode(to: &$0) } }
}

/// `_Tt_context::setName`: `[$]` then letters, digits and underscores.
func checkedSlotName(_ name: String) throws -> String {
    let body = name.utf8.first == UInt8(ascii: "$") ? name.utf8.dropFirst() : name.utf8[...]
    let isPlain = body.allSatisfy { byte in
        switch byte {
        case 0x30...0x39, 0x41...0x5a, 0x61...0x7a, 0x5f: return true
        default: return false
        }
    }
    guard isPlain else { throw TtStatus.errSlotName }
    return name
}

func contextArgument(_ value: TtArg.Value) -> TtArg {
    if case .int = value { return TtArg(mode: .inout, type: "integer", value: value) }
    return TtArg(mode: .inout, type: "string", value: value)
}
