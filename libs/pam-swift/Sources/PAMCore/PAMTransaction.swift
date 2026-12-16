import Foundation

public final class PAMTransaction {
    public private(set) var service: String
    public private(set) var closed = false
    private var conversation: PAMConversation?
    private var values: [PAMItem: Data] = [:]
    private var moduleData: [String: (value: AnyObject, cleanup: ((AnyObject, PAMStatus) -> Void)?)] = [:]
    private var cleanupOrder: [String] = []
    private let lock = NSRecursiveLock()

    public init(service: String, user: String? = nil, conversation: PAMConversation? = nil) {
        self.service = service
        self.conversation = conversation
        values[.service] = Data(service.utf8) + Data([0])
        if let user { values[.user] = Data(user.utf8) + Data([0]) }
    }

    public func set(_ item: PAMItem, string: String?) throws {
        lock.lock(); defer { lock.unlock() }
        guard !closed else { throw PAMStatus.systemError }
        if item == .conversation || (item == .service && string == nil) { throw PAMStatus.symbolError }
        if item == .authToken || item == .oldAuthToken { erase(&values[item]) }
        guard let string else { values.removeValue(forKey: item); return }
        values[item] = Data(string.utf8) + Data([0])
        if item == .service { service = string }
    }

    public func string(for item: PAMItem) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard let data = values[item] else { return nil }
        let bytes = data.prefix { $0 != 0 }
        return String(decoding: bytes, as: UTF8.self)
    }

    public func converse(_ messages: [PAMMessage]) throws -> [PAMResponse] {
        lock.lock(); defer { lock.unlock() }
        guard !closed, let conversation, let responses = conversation(messages),
              responses.count == messages.count else { throw PAMStatus.conversationError }
        return responses
    }

    public func setConversation(_ conversation: PAMConversation?) throws {
        lock.lock(); defer { lock.unlock() }
        guard !closed else { throw PAMStatus.systemError }
        self.conversation = conversation
    }

    public func getUser(prompt override: String? = nil) throws -> String {
        if let user = string(for: .user), !user.isEmpty { return user }
        let prompt = override ?? string(for: .userPrompt) ?? "Please enter user name: "
        for _ in 0..<32 {
            let response = try converse([PAMMessage(style: .promptEchoOn, text: prompt)])[0]
            guard response.status == 0 else { throw PAMStatus.conversationError }
            if let user = response.text, !user.isEmpty {
                try set(.user, string: user)
                return user
            }
        }
        throw PAMStatus.maxTries
    }

    public func getAuthToken(prompt: String, old: Bool = false) throws -> String {
        if let token = string(for: old ? .oldAuthToken : .authToken), !token.isEmpty { return token }
        let response = try converse([PAMMessage(style: .promptEchoOff, text: prompt)])[0]
        guard response.status == 0, let token = response.text else { throw PAMStatus.conversationError }
        try set(old ? .oldAuthToken : .authToken, string: token)
        return token
    }

    public func setModuleData(_ value: AnyObject, name: String,
                              cleanup: ((AnyObject, PAMStatus) -> Void)? = nil) throws {
        lock.lock(); defer { lock.unlock() }
        guard !closed else { throw PAMStatus.systemError }
        if moduleData[name] == nil { cleanupOrder.append(name) }
        moduleData[name] = (value, cleanup)
    }

    public func moduleData(named name: String) throws -> AnyObject {
        lock.lock(); defer { lock.unlock() }
        guard !closed, let entry = moduleData[name] else { throw PAMStatus.noModuleData }
        return entry.value
    }

    public func end(status: PAMStatus) {
        lock.lock(); defer { lock.unlock() }
        guard !closed else { return }
        closed = true
        for name in cleanupOrder.reversed() {
            guard let entry = moduleData[name] else { continue }
            entry.cleanup?(entry.value, status)
        }
        moduleData.removeAll(); cleanupOrder.removeAll()
        for item in [PAMItem.authToken, .oldAuthToken] { erase(&values[item]) }
        values.removeAll()
    }

    private func erase(_ data: inout Data?) {
        guard var bytes = data else { return }
        if !bytes.isEmpty { bytes.resetBytes(in: 0..<bytes.count) }
        data = nil
    }
}
