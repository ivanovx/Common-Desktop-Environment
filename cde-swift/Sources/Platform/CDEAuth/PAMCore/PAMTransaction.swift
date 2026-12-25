import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// FreeBSD's pthread_mutex_t is a pointer, and the functions take a
// pointer to an optional one.
#if os(FreeBSD) || os(OpenBSD)
private typealias MutexStorage = pthread_mutex_t?
#else
private typealias MutexStorage = pthread_mutex_t
#endif

/// C низ, чийто адрес се дава на модулите. Изчиства се при освобождаване.
final class PAMBuffer {
    let pointer: UnsafeMutablePointer<CChar>
    private let size: Int

    init(_ text: String) {
        let bytes = text.utf8.prefix { $0 != 0 }
        size = bytes.count + 1
        pointer = .allocate(capacity: size)
        for (index, byte) in bytes.enumerated() { pointer[index] = CChar(bitPattern: byte) }
        pointer[size - 1] = 0
    }

    init(copying text: UnsafePointer<CChar>) {
        size = strlen(text) + 1
        pointer = .allocate(capacity: size)
        pointer.update(from: text, count: size)
    }

    var text: String { String(cString: pointer) }

    deinit {
        explicit_bzero(pointer, size)
        pointer.deallocate()
    }
}

/// Една PAM транзакция. За C кода е непрозрачният `pam_handle_t` (`handle`), а
/// за Swift програмите е целият интерфейс: pam_start е init, pam_end е end().
public final class PAMTransaction {
    /// Какво прави модулът с предишните си данни при смяна или край.
    public typealias DataCleanup = (UnsafeMutableRawPointer?, Int32) -> Void

    public let handle: OpaquePointer
    public private(set) var isEnded = false

    private let loader: PAMConfigurationLoader
    private var configuration: PAMServiceConfiguration
    private let resolver: PAMModuleResolving

    private var items: [PAMItem: PAMBuffer] = [:]
    private var environment: [(name: String, entry: PAMBuffer)] = []
    private var moduleData: [(name: String, pointer: UnsafeMutableRawPointer?, cleanup: DataCleanup?)] = []
    private var chains: [PAMModuleType: [PAMStatus?]] = [:]

    private let conversationBox = ConversationBox()
    let conversation: UnsafeMutablePointer<pam_conv>
    var failDelayCallback: UnsafeMutableRawPointer?
    private(set) var xauthData: UnsafeMutablePointer<pam_xauth_data>?
    private var requestedDelay: UInt32 = 0
    /// Паметта, върната от pam_modutil_*; живее до края на транзакцията.
    private var allocations: [UnsafeMutableRawPointer] = []

    private(set) var running: (entry: PAMConfigEntry, operation: PAMOperation)?

    // MARK: начало и край

    /// nil за `resolver` е истинският: модули от диска и вградените.
    public init(service: String, user: String? = nil, loader: PAMConfigurationLoader = .system(),
                resolver: PAMModuleResolving? = nil, conversation: PAMConversation? = nil) throws {
        do {
            configuration = try loader.load(service: service)
        } catch let error as PAMConfigurationError {
            logToSystem(LOG_ERR, error.description)
            throw PAMStatus.abort
        }
        self.loader = loader
        self.resolver = resolver ?? PAMModuleLoader(requireTrustedOwner: loader.requireTrustedOwner)
        // Адресът е само ключ в таблицата на живите транзакции.
        handle = OpaquePointer(UnsafeMutableRawPointer.allocate(byteCount: 16, alignment: 16))
        self.conversation = .allocate(capacity: 1)
        self.conversation.initialize(to: pam_conv(conv: nil, appdata_ptr: nil))
        items[.service] = PAMBuffer(service.lowercased())
        if let user { items[.user] = PAMBuffer(user) }
        if let conversation { setConversation(conversation) }
        LiveTransactions.add(self)
    }

    deinit {
        end()
        conversation.deallocate()
        UnsafeMutableRawPointer(handle).deallocate()
    }

    /// pam_end: вика cleanup функциите и изчиства паролите.
    public func end(status: PAMStatus = .success) { end(rawStatus: status.rawValue) }

    func end(rawStatus: Int32) {
        guard !isEnded else { return }
        // Cleanup функциите още могат да питат за елементите.
        while let data = moduleData.popLast() { data.cleanup?(data.pointer, rawStatus) }
        isEnded = true
        LiveTransactions.remove(self)
        items = [:]
        environment = []
        setXauthData(nil)
        for allocation in allocations { free(allocation) }
        allocations = []
        (resolver as? PAMModuleLoader)?.unload()
    }

    // MARK: елементи

    public var service: String { string(.service) ?? "" }

    public func string(_ item: PAMItem) -> String? { items[item]?.text }
    func pointer(_ item: PAMItem) -> UnsafeMutablePointer<CChar>? { items[item]?.pointer }

    @discardableResult
    public func set(_ item: PAMItem, _ value: String?) -> PAMStatus {
        set(item, buffer: value.map { PAMBuffer($0) })
    }

    func set(_ item: PAMItem, buffer: PAMBuffer?) -> PAMStatus {
        guard !isEnded else { return .systemError }
        if item == .service {
            guard let buffer else { return .badItem }
            let name = buffer.text.lowercased()
            do {
                configuration = try loader.load(service: name)
            } catch {
                logToSystem(LOG_ERR, "service \(name): \(error)")
                return .abort
            }
            chains = [:]
            items[.service] = PAMBuffer(name)
            return .success
        }
        items[item] = buffer
        return .success
    }

    func setXauthData(_ source: UnsafePointer<pam_xauth_data>?) {
        if let old = xauthData {
            free(old.pointee.name)
            if let data = old.pointee.data { explicit_bzero(data, Int(old.pointee.datalen)) }
            free(old.pointee.data)
            old.deallocate()
            xauthData = nil
        }
        guard let source = source?.pointee, source.namelen >= 0, source.datalen >= 0 else { return }
        func copy(_ bytes: UnsafeMutablePointer<CChar>?, _ count: Int32) -> UnsafeMutablePointer<CChar>? {
            guard let bytes, let memory = malloc(Int(count) + 1) else { return nil }
            memcpy(memory, bytes, Int(count))
            memory.storeBytes(of: 0, toByteOffset: Int(count), as: UInt8.self)
            return memory.assumingMemoryBound(to: CChar.self)
        }
        let target = UnsafeMutablePointer<pam_xauth_data>.allocate(capacity: 1)
        target.initialize(to: pam_xauth_data(namelen: source.namelen, name: copy(source.name, source.namelen),
                                             datalen: source.datalen, data: copy(source.data, source.datalen)))
        xauthData = target
    }

    /// Бисквитката на X сървъра, която pam_systemd и pam_xauth препращат.
    public func setXAuthority(name: String, data: [UInt8]) {
        name.withCString { cName in
            data.withUnsafeBufferPointer { bytes in
                bytes.baseAddress.map { UnsafeMutableRawPointer(mutating: $0) }.map { raw in
                    var value = pam_xauth_data(
                        namelen: Int32(strlen(cName)), name: UnsafeMutablePointer(mutating: cName),
                        datalen: Int32(bytes.count), data: raw.assumingMemoryBound(to: CChar.self))
                    setXauthData(&value)
                }
            }
        }
    }

    // MARK: среда

    /// "ИМЕ=стойност" задава, "ИМЕ=" задава празна, "ИМЕ" маха.
    @discardableResult
    public func putEnvironment(_ assignment: String) -> PAMStatus {
        let name = String(assignment.prefix { $0 != "=" })
        guard !isEnded, !name.isEmpty else { return .badItem }
        let index = environment.firstIndex { $0.name == name }
        guard name.utf8.count != assignment.utf8.count else {
            guard let index else { return .badItem }
            environment.remove(at: index)
            return .success
        }
        let entry = (name: name, entry: PAMBuffer(assignment))
        if let index { environment[index] = entry } else { environment.append(entry) }
        return .success
    }

    /// Средата, събрана от модулите, като "ИМЕ=стойност".
    public var environmentList: [String] { environment.map(\.entry.text) }

    func environmentValue(_ name: String) -> UnsafeMutablePointer<CChar>? {
        environment.first { $0.name == name }.map { $0.entry.pointer + $0.name.utf8.count + 1 }
    }

    // MARK: данни на модулите

    func setData(_ name: String, _ pointer: UnsafeMutableRawPointer?, cleanup: DataCleanup?) {
        if let index = moduleData.firstIndex(where: { $0.name == name }) {
            let old = moduleData[index]
            moduleData[index] = (name, pointer, cleanup)
            old.cleanup?(old.pointer, PAMFlags.dataReplace | PAMStatus.success.rawValue)
        } else {
            moduleData.append((name, pointer, cleanup))
        }
    }

    /// nil, ако няма такива данни; вътрешното nil е зададен празен указател.
    func data(_ name: String) -> UnsafeMutableRawPointer?? {
        moduleData.first { $0.name == name }.map(\.pointer)
    }

    func keep(_ allocation: UnsafeMutableRawPointer) { allocations.append(allocation) }

    // MARK: разговор

    /// Разговорът на Swift програма. Модулите го виждат като обикновен pam_conv.
    public func setConversation(_ body: @escaping PAMConversation) {
        conversationBox.body = body
        conversation.pointee = pam_conv(conv: conversationTrampoline,
                                        appdata_ptr: Unmanaged.passUnretained(conversationBox).toOpaque())
    }

    public func converse(_ messages: [PAMMessage]) throws -> [PAMResponse] {
        try converse(messages, appData: conversation.pointee.appdata_ptr)
    }

    func converse(_ messages: [PAMMessage], appData: UnsafeMutableRawPointer?) throws -> [PAMResponse] {
        guard !isEnded, !messages.isEmpty, messages.count <= PAM_MAX_NUM_MSG,
              let callback = conversation.pointee.conv else { throw PAMStatus.conversationError }
        let texts = messages.map { PAMBuffer($0.text) }
        // Последователни структури и указатели към тях: вярно е и за програмите,
        // които четат (*msg)[i] (Solaris), и за тези с msg[i] (Linux).
        let structures = UnsafeMutablePointer<pam_message>.allocate(capacity: messages.count)
        let pointers = UnsafeMutablePointer<UnsafePointer<pam_message>?>.allocate(capacity: messages.count)
        defer { structures.deallocate(); pointers.deallocate() }
        for index in messages.indices {
            structures[index] = pam_message(msg_style: messages[index].style, msg: texts[index].pointer)
            pointers[index] = UnsafePointer(structures + index)
        }

        var responses: UnsafeMutablePointer<pam_response>?
        let code = withExtendedLifetime(texts) {
            callback(Int32(messages.count), pointers, &responses, appData)
        }
        guard code == PAM_SUCCESS else {
            // При грешка отговорите не се освобождават: програмата не ги е дала.
            throw PAMStatus(rawValue: code) ?? .conversationError
        }
        guard let responses else {
            let needsAnswer = messages.contains {
                $0.style == PAM_PROMPT_ECHO_OFF || $0.style == PAM_PROMPT_ECHO_ON
            }
            if needsAnswer { throw PAMStatus.conversationError }
            return messages.map { _ in PAMResponse() }
        }
        defer { freeResponses(responses, count: messages.count) }
        return messages.indices.map { PAMResponse(text: responses[$0].resp.map { String(cString: $0) }) }
    }

    public func show(_ text: String, style: PAMMessageStyle = .information) {
        _ = try? converse([PAMMessage(style: style, text: text)])
    }

    /// pam_get_user
    public func getUser(prompt: String? = nil) throws -> String {
        if let user = string(.user) { return user }
        let text = prompt ?? string(.userPrompt) ?? "login: "
        guard let user = try converse([PAMMessage(style: .promptEchoOn, text: text)])[0].text else {
            throw PAMStatus.conversationError
        }
        _ = set(.user, user)
        return user
    }

    /// pam_get_authtok: вече въведената парола или нова от потребителя. При
    /// смяна на парола (`verify`) новата се иска два пъти.
    public func getAuthToken(_ item: PAMItem = .authToken, prompt: String? = nil,
                             verify: Bool? = nil) throws -> String {
        guard item.isSecret else { throw PAMStatus.systemError }
        if let token = string(item) { return token }

        let arguments = running?.entry.arguments ?? []
        let changing = item == .authToken && running?.operation.moduleType == .password
        if changing && arguments.contains("use_authtok") { throw PAMStatus.authTokenError }
        if !changing && arguments.contains("use_first_pass") { throw PAMStatus.authenticationError }

        func ask(_ text: String) throws -> String {
            guard let answer = try converse([PAMMessage(style: .promptEchoOff, text: text)])[0].text else {
                throw PAMStatus.conversationError
            }
            return answer
        }
        let kind = string(.authTokenType).map { $0 + " " } ?? ""
        let token = try ask(prompt ?? (changing ? "New \(kind)password: "
            : item == .oldAuthToken ? "Current \(kind)password: " : "Password: "))
        if verify ?? changing { try confirm(token, kind: kind, ask: ask) }
        _ = set(item, token)
        return token
    }

    func confirm(_ token: String, kind: String? = nil, ask: ((String) throws -> String)? = nil) throws {
        let kind = kind ?? string(.authTokenType).map { $0 + " " } ?? ""
        let ask = ask ?? { text in
            guard let answer = try self.converse([PAMMessage(style: .promptEchoOff, text: text)])[0].text else {
                throw PAMStatus.conversationError
            }
            return answer
        }
        if try ask("Retype new \(kind)password: ") != token {
            show("Sorry, passwords do not match.", style: .error)
            throw PAMStatus.tryAgain
        }
    }

    // MARK: операции

    @discardableResult
    public func authenticate(flags: Int32 = 0) -> PAMStatus {
        requestedDelay = 0
        let status = run(.authenticate, flags: flags)
        forgetSecrets()
        applyDelay(status)
        return status
    }

    @discardableResult
    public func setCredentials(flags: Int32 = PAMFlags.establishCredentials) -> PAMStatus {
        run(.setCredentials, flags: flags == 0 ? PAMFlags.establishCredentials : flags)
    }

    @discardableResult
    public func accountManagement(flags: Int32 = 0) -> PAMStatus { run(.accountManagement, flags: flags) }
    @discardableResult
    public func openSession(flags: Int32 = 0) -> PAMStatus { run(.openSession, flags: flags) }
    @discardableResult
    public func closeSession(flags: Int32 = 0) -> PAMStatus { run(.closeSession, flags: flags) }

    /// pam_chauthtok: всички модули първо проверяват дали могат, после сменят.
    @discardableResult
    public func changeAuthToken(flags: Int32 = 0) -> PAMStatus {
        guard flags & (PAMFlags.preliminaryPasswordCheck | PAMFlags.updateAuthToken) == 0 else {
            return .systemError
        }
        requestedDelay = 0
        var status = run(.preliminaryPasswordChange, flags: flags | PAMFlags.preliminaryPasswordCheck)
        if status == .success { status = run(.updatePassword, flags: flags | PAMFlags.updateAuthToken) }
        forgetSecrets()
        applyDelay(status)
        return status
    }

    private func run(_ operation: PAMOperation, flags: Int32) -> PAMStatus {
        // Модул не може да пуска стекове върху собствената си транзакция.
        guard !isEnded, running == nil else { return .systemError }
        let type = operation.moduleType
        var chain = chains[type] ?? []
        let status = PAMStack(entries: configuration.stacks[type] ?? [], resolver: resolver)
            .run(operation, flags: flags, in: self, chain: &chain)
        chains[type] = chain
        return status
    }

    func whileRunning(_ entry: PAMConfigEntry, _ operation: PAMOperation, _ body: () -> PAMStatus) -> PAMStatus {
        running = (entry, operation)
        defer { running = nil }
        return body()
    }

    private func forgetSecrets() {
        items[.authToken] = nil
        items[.oldAuthToken] = nil
    }

    // MARK: забавяне след неуспех

    /// Най-дългото забавяне (микросекунди), поискано от модулите.
    func requestDelay(_ microseconds: UInt32) { requestedDelay = max(requestedDelay, microseconds) }

    private typealias DelayFunction = @convention(c) (Int32, UInt32, UnsafeMutableRawPointer?) -> Void

    private func applyDelay(_ status: PAMStatus) {
        // ±25%, за да не личи от времето кой модул е отказал.
        let delay = UInt32(Double(requestedDelay) * Double.random(in: 0.75...1.25))
        requestedDelay = 0
        if let callback = failDelayCallback {
            unsafeBitCast(callback, to: DelayFunction.self)(status.rawValue, delay, conversation.pointee.appdata_ptr)
        } else if status != .success, delay > 0 {
            var left = timespec(tv_sec: Int(delay / 1_000_000), tv_nsec: Int(delay % 1_000_000) * 1000)
            var request = left
            while nanosleep(&request, &left) == -1 && errno == EINTR { request = left }
        }
    }

    // MARK: журнал

    func log(_ priority: Int32, _ text: String) {
        var origin = service
        if let running {
            var module = running.entry.modulePath[...]
            if let slash = module.lastIndex(of: "/") { module = module[module.index(after: slash)...] }
            module = module.prefix { $0 != "." }
            origin = "\(module)(\(service):\(running.operation.logName))"
        }
        cpam_syslog(priority | 10 << 3, "\(origin): \(text)")   // LOG_AUTHPRIV
    }
}

// MARK: разговорът през C границата

private final class ConversationBox { var body: PAMConversation? }

private let conversationTrampoline: @convention(c) (
    Int32, UnsafeMutablePointer<UnsafePointer<pam_message>?>?,
    UnsafeMutablePointer<UnsafeMutablePointer<pam_response>?>?, UnsafeMutableRawPointer?
) -> Int32 = { count, messages, output, appData in
    guard let messages, let output, let appData, count > 0, count <= PAM_MAX_NUM_MSG,
          let body = Unmanaged<ConversationBox>.fromOpaque(appData).takeUnretainedValue().body else {
        return PAM_CONV_ERR
    }
    let request = (0..<Int(count)).map { index -> PAMMessage in
        let message = messages[index]?.pointee
        return PAMMessage(style: message?.msg_style ?? 0, text: message?.msg.map { String(cString: $0) } ?? "")
    }
    guard let answers = body(request), answers.count == request.count,
          let memory = calloc(answers.count, MemoryLayout<pam_response>.stride) else { return PAM_CONV_ERR }
    let responses = memory.bindMemory(to: pam_response.self, capacity: answers.count)
    for index in answers.indices { responses[index].resp = answers[index].text.flatMap { strdup($0) } }
    output.pointee = responses
    return PAM_SUCCESS
}

func freeResponses(_ responses: UnsafeMutablePointer<pam_response>, count: Int) {
    for index in 0..<count {
        if let text = responses[index].resp {
            explicit_bzero(text, strlen(text))
            free(text)
        }
    }
    free(responses)
}

// MARK: живите транзакции

/// C кодът дава обратно само указател; тук се вижда дали е от жива транзакция.
enum LiveTransactions {
    private struct Weak { unowned(unsafe) let transaction: PAMTransaction }
    private static var table: [UInt: Weak] = [:]
    private static var owned: [UInt: PAMTransaction] = [:]
    private static let mutex: UnsafeMutablePointer<MutexStorage> = {
        let mutex = UnsafeMutablePointer<MutexStorage>.allocate(capacity: 1)
        pthread_mutex_init(mutex, nil)
        return mutex
    }()

    private static func locked<T>(_ body: () -> T) -> T {
        pthread_mutex_lock(mutex)
        defer { pthread_mutex_unlock(mutex) }
        return body()
    }

    private static func key(_ handle: OpaquePointer) -> UInt { UInt(bitPattern: UnsafeRawPointer(handle)) }

    static func add(_ transaction: PAMTransaction) {
        locked { table[key(transaction.handle)] = Weak(transaction: transaction) }
    }

    static func remove(_ transaction: PAMTransaction) {
        locked { _ = table.removeValue(forKey: key(transaction.handle)) }
    }

    static func find(_ handle: OpaquePointer?) -> PAMTransaction? {
        guard let handle else { return nil }
        return locked { table[key(handle)]?.transaction }
    }

    /// Транзакция, започната от C кода: живее до pam_end.
    static func own(_ transaction: PAMTransaction) {
        locked { owned[key(transaction.handle)] = transaction }
    }

    static func disown(_ handle: OpaquePointer) -> PAMTransaction? {
        locked { owned.removeValue(forKey: key(handle)) }
    }
}
