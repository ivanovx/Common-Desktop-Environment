// Patterns as applications hold them (lib/api/c/api_pattern.C).

import Foundation
import ToolTalkCore

/// `TT_CATEGORY_LAST`, what a pattern has until its category is set.
private let noCategory = TtCategory(rawValue: 5)

public final class TtClientPattern: @unchecked Sendable {
    unowned let client: ToolTalkClient
    public let id: String
    private var contents: TtPattern
    var isRegistered = false
    private var callbacks: [TtMessageCallback] = []
    private var userData: [Int32: Any] = [:]

    init(client: ToolTalkClient, id: String) {
        self.client = client
        self.id = id
        contents = TtPattern(id: id)
        contents.category = noCategory
    }

    /// What is sent to the session when the pattern is registered.
    public var record: TtPattern { client.locked { contents } }

    private func change(_ body: (inout TtPattern) -> Void) { client.locked { body(&contents) } }

    public var category: TtCategory { record.category }
    public func setCategory(_ value: TtCategory) { change { $0.category = value } }
    public func add(class value: TtClass) { change { $0.classes |= value.bit } }
    public func add(state value: TtState) { change { $0.states |= value.bit } }
    public func add(address value: TtAddress) { change { $0.paradigms |= value.bit } }
    public func add(scope value: TtScope) { change { $0.scopes |= value.bit } }
    public func add(disposition value: TtDisposition) { change { $0.reliabilities |= value.bit } }

    private func add(_ value: String, to field: WritableKeyPath<TtPattern, [String?]?>) {
        change { record in
            guard !(record[keyPath: field] ?? []).contains(value) else { return }
            record[keyPath: field] = (record[keyPath: field] ?? []) + [value]
        }
    }

    public func add(op: String) { add(op, to: \.ops) }
    public func add(sender: String) { add(sender, to: \.senders) }
    public func add(senderPtype: String) { add(senderPtype, to: \.senderPtypes) }
    public func add(opnum: Int32) {
        change { if !($0.opnums ?? []).contains(opnum) { $0.opnums = ($0.opnums ?? []) + [opnum] } }
    }
    public func add(file: String) throws {
        guard !file.isEmpty else { throw TtStatus.errFile }
        add(NetworkPath.make(file), to: \.files)
    }
    public func add(session: String) throws { add(try client.session(id: session).id, to: \.sessions) }
    public func add(otype: String) throws {
        try client.validateOtype(otype)
        add(otype, to: \.otypes)
    }
    /// The object must exist; `.wrnStaleObjid` says that it has moved.
    @discardableResult
    public func add(object: String) throws -> TtStatus {
        let spec: ObjectSpec
        do { spec = try client.spec(object) } catch { throw TtStatus.errObjid }
        add(object, to: \.objects)
        return spec.lookupStatus
    }
    /// `.unset` accepts any value.
    public func addArg(_ mode: TtMode, _ type: String, value: TtArg.Value = .unset) {
        change { $0.args = ($0.args ?? []) + [TtArg(mode: mode, type: type, value: value)] }
    }
    /// Without a value the slot only has to be there.
    public func addContext(_ slot: String, _ value: TtArg.Value? = nil) throws {
        let name = try checkedSlotName(slot)
        change { record in
            var contexts = record.contexts ?? []
            let place: Int
            if let known = contexts.firstIndex(where: { $0.slotName == name }) { place = known } else {
                place = contexts.firstIndex { $0.slotName.orEmpty > name } ?? contexts.endIndex
                contexts.insert(TtPatternContext(slotName: name), at: place)
            }
            if let value { contexts[place].values = (contexts[place].values ?? []) + [contextArgument(value)] }
            record.contexts = contexts
        }
    }

    public func addCallback(_ callback: @escaping TtMessageCallback) { client.locked { callbacks.append(callback) } }
    var callbackList: [TtMessageCallback] { client.locked { callbacks.reversed() } }
    public func userData(_ key: Int32) -> Any? { client.locked { userData[key] } }
    public func setUserData(_ key: Int32, _ value: Any?) { client.locked { userData[key] = value } }

    @discardableResult public func register() throws -> TtStatus { try client.register(self) }
    @discardableResult public func unregister() throws -> TtStatus { try client.unregister(self) }
    @discardableResult public func destroy() throws -> TtStatus { try client.destroy(self) }
}

public extension ToolTalkClient {
    func createPattern() throws -> TtClientPattern {
        let process = try process()
        let pattern = TtClientPattern(client: self, id: "\(nextPatternID()):\(process.id)")
        locked { patterns[pattern.id] = pattern }
        return pattern
    }

    @discardableResult
    func register(_ pattern: TtClientPattern) throws -> TtStatus {
        guard !locked({ pattern.isRegistered }) else { throw TtStatus.errInvalid }
        let record = pattern.record
        let (process, session) = try committed()
        guard record.category != noCategory else { throw TtStatus.errCategory }
        let procedure: TtProcedure = (record.contexts ?? []).isEmpty ? .addPattern : .addPatternWithContext
        try session.status(procedure) { w in
            w.procid(process)
            w.pointer(record) { $1.encode(to: &$0) }
        }.orThrow()
        locked { pattern.isRegistered = true }
        // Senders in other sessions learn of us from the file's entry.
        var worst: TtStatus?
        if record.scopes & (TtScope.file.bit | TtScope.both.bit) != 0 {
            for case let file? in record.files ?? [] {
                do {
                    try onDatabase(of: file) {
                        try $0.ensureFile(file)
                        try $0.addSession(session.processTreeID, to: file)
                    }
                } catch let status as TtStatus { worst = status }
            }
        }
        if let worst { throw worst }
        return .ok
    }

    @discardableResult
    func unregister(_ pattern: TtClientPattern) throws -> TtStatus {
        guard locked({ pattern.isRegistered }) else { return .ok }
        let status = try withdraw(pattern)
        if status == .ok { locked { pattern.isRegistered = false } }
        return status
    }

    @discardableResult
    func destroy(_ pattern: TtClientPattern) throws -> TtStatus {
        defer { locked { patterns[pattern.id] = nil } }
        let status = try withdraw(pattern)
        return status == .wrnNotFound ? .ok : status
    }

    private func withdraw(_ pattern: TtClientPattern) throws -> TtStatus {
        let (process, session) = try committed()
        return try session.status(.deletePattern) { $0.procid(process); $0.ttString(pattern.id) }.orThrow()
    }
}
