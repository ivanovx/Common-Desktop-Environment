import CPAM
import Foundation
#if os(Linux)
import Glibc
private let pamRTLDNow = RTLD_NOW
private let pamRTLDLocal = RTLD_LOCAL
#else
import Darwin
private let pamRTLDNow = RTLD_NOW
private let pamRTLDLocal = RTLD_LOCAL
#endif

private typealias PAMModuleFunction = @convention(c) (
    OpaquePointer, Int32, Int32, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
) -> Int32

private func pamDuplicateCString(_ value: String) -> UnsafeMutablePointer<CChar>? {
    value.withCString { strdup($0) }
}

private final class PAMNativeValue {
    let pointer: UnsafeMutableRawPointer
    let size: Int
    let sensitive: Bool
    private let release: (UnsafeMutableRawPointer) -> Void
    init(pointer: UnsafeMutableRawPointer, size: Int, sensitive: Bool = false,
         release: @escaping (UnsafeMutableRawPointer) -> Void = { $0.deallocate() }) {
        self.pointer = pointer; self.size = size; self.sensitive = sensitive; self.release = release
    }
    deinit {
        if sensitive { pointer.initializeMemory(as: UInt8.self, repeating: 0, count: size) }
        release(pointer)
    }
}

private final class PAMDataBox: NSObject {
    let pointer: UnsafeMutableRawPointer?
    let cleanup: (@convention(c) (OpaquePointer?, UnsafeMutableRawPointer?, Int32) -> Void)?
    init(pointer: UnsafeMutableRawPointer?,
         cleanup: (@convention(c) (OpaquePointer?, UnsafeMutableRawPointer?, Int32) -> Void)?) {
        self.pointer = pointer; self.cleanup = cleanup
    }
}

private final class PAMCDEContext: PAMModuleResolving {
    let handle: OpaquePointer
    var service: String
    let transaction: PAMTransaction
    var config: [PAMConfigEntry]
    var values: [Int32: PAMNativeValue] = [:]
    var modules: [String: UnsafeMutableRawPointer] = [:]
    let lock = NSRecursiveLock()

    init(handle: OpaquePointer, service: String, user: String?,
         conversation: PAMConversation?, config: [PAMConfigEntry]) {
        self.handle = handle; self.service = service; self.config = config
        transaction = PAMTransaction(service: service, user: user, conversation: conversation)
    }

    func setString(_ type: Int32, _ value: UnsafePointer<CChar>?) -> Int32 {
        guard let item = PAMItem(rawValue: type), item != .conversation else { return PAMStatus.symbolError.rawValue }
        if item == .service && value == nil { return PAMStatus.symbolError.rawValue }
        lock.lock(); defer { lock.unlock() }
        guard let value else {
            do {
                try transaction.set(item, string: nil)
                values.removeValue(forKey: type)
                return PAMStatus.success.rawValue
            }
            catch let status as PAMStatus { return status.rawValue }
            catch { return PAMStatus.systemError.rawValue }
        }
        let text = String(cString: value)
        var nextConfig: [PAMConfigEntry]?
        if item == .service {
            do { nextConfig = try readConfiguration(service: text) }
            catch let status as PAMStatus { return status.rawValue }
            catch { return PAMStatus.serviceError.rawValue }
        }
        let buffer = pamDuplicateCString(text)
        guard let buffer else { return PAMStatus.bufferError.rawValue }
        let isSecret = item == .authToken || item == .oldAuthToken
        let nativeValue = PAMNativeValue(pointer: UnsafeMutableRawPointer(buffer), size: text.utf8.count + 1,
                                         sensitive: isSecret, release: { free($0) })
        do {
            try transaction.set(item, string: text)
            values[type] = nativeValue
            if item == .service, let nextConfig {
                service = text
                config = nextConfig
            }
            return PAMStatus.success.rawValue
        }
        catch let status as PAMStatus { return status.rawValue }
        catch { return PAMStatus.systemError.rawValue }
    }

    func setConversation(_ source: UnsafeRawPointer?) -> Int32 {
        lock.lock(); defer { lock.unlock() }
        values.removeValue(forKey: PAMItem.conversation.rawValue)
        guard let source else {
            do { try transaction.setConversation(nil); return PAMStatus.success.rawValue }
            catch let status as PAMStatus { return status.rawValue }
            catch { return PAMStatus.systemError.rawValue }
        }
        let size = MemoryLayout<pam_conv>.size
        let copy = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<pam_conv>.alignment)
        copy.copyMemory(from: source, byteCount: size)
        values[PAMItem.conversation.rawValue] = PAMNativeValue(pointer: copy, size: size)
        do { try transaction.setConversation(startConversation(source.assumingMemoryBound(to: pam_conv.self))) }
        catch let status as PAMStatus { return status.rawValue }
        catch { return PAMStatus.systemError.rawValue }
        return PAMStatus.success.rawValue
    }

    func item(_ type: Int32) -> UnsafeMutableRawPointer? {
        lock.lock(); defer { lock.unlock() }
        return values[type]?.pointer
    }

    func configurationEntries(for type: PAMModuleType) -> [PAMConfigEntry] {
        PAMConfigurationParser.entries(for: service, type: type, in: config)
    }

    func module(for entry: PAMConfigEntry) throws -> PAMModule {
        let path = try resolveModulePath(entry.modulePath)
        lock.lock(); defer { lock.unlock() }
        if modules[path] == nil {
            try validateModule(at: path)
            let loadedModule = path.withCString { dlopen($0, pamRTLDNow | pamRTLDLocal) }
            guard let loaded = loadedModule else { throw PAMStatus.openError }
            modules[path] = loaded
        }
        guard let loaded = modules[path] else { throw PAMStatus.openError }
        return PAMCDEModule(handle: handle, library: loaded)
    }

    func closeModules() {
        lock.lock(); defer { lock.unlock() }
        for module in modules.values { dlclose(module) }
        modules.removeAll()
    }

    private func resolveModulePath(_ module: String) throws -> String {
        if module.hasPrefix("/") { return module }
        var roots = ["/usr/lib/security", "/usr/lib64/security", "/lib/security",
                     "/lib/x86_64-linux-gnu/security", "/usr/lib/x86_64-linux-gnu/security",
                     "/usr/dt/lib/security", "/usr/local/dt/lib/security"]
        if let installationTop = ProcessInfo.processInfo.environment["CDE_INSTALLATION_TOP"],
           !installationTop.isEmpty {
            roots.insert(URL(fileURLWithPath: installationTop)
                .appendingPathComponent("lib/security").path, at: 0)
        }
        if let match = roots.map({ URL(fileURLWithPath: $0).appendingPathComponent(module).path })
            .first(where: FileManager.default.fileExists(atPath:)) { return match }
        throw PAMStatus.openError
    }

    private func validateModule(at path: String) throws {
        try requireTrustedRootPath(path)
    }
}

private final class PAMCDEModule: PAMModule {
    let handle: OpaquePointer
    let library: UnsafeMutableRawPointer
    init(handle: OpaquePointer, library: UnsafeMutableRawPointer) { self.handle = handle; self.library = library }

    func invoke(_ operation: PAMOperation, flags: Int32, in transaction: PAMTransaction,
                arguments: [String]) -> PAMStatus {
        let symbol: String
        switch operation {
        case .authenticate: symbol = "pam_sm_authenticate"
        case .setCredentials: symbol = "pam_sm_setcred"
        case .accountManagement: symbol = "pam_sm_acct_mgmt"
        case .openSession: symbol = "pam_sm_open_session"
        case .closeSession: symbol = "pam_sm_close_session"
        case .preliminaryPasswordChange, .updatePassword: symbol = "pam_sm_chauthtok"
        }
        guard let raw = symbol.withCString({ dlsym(library, $0) }) else { return .symbolError }
        let function = unsafeBitCast(raw, to: PAMModuleFunction.self)
        var argv = arguments.map(pamDuplicateCString)
        defer { for pointer in argv { if let pointer { free(pointer) } } }
        let result = argv.withUnsafeMutableBufferPointer {
            function(handle, flags, Int32(arguments.count), $0.baseAddress)
        }
        return PAMStatus(rawValue: result) ?? .serviceError
    }
}

private let pamContextsLock = NSRecursiveLock()
private var pamContexts: [UInt: PAMCDEContext] = [:]
private let pamErrorPointers: [UnsafeMutablePointer<CChar>] = PAMStatus.allCases.map { pamDuplicateCString($0.message)! }
private let pamUnknownErrorPointer = pamDuplicateCString("Unknown error")!

private func context(_ handle: OpaquePointer?) -> PAMCDEContext? {
    guard let handle else { return nil }
    pamContextsLock.lock(); defer { pamContextsLock.unlock() }
    return pamContexts[UInt(bitPattern: UnsafeRawPointer(handle))]
}

private func requireTrustedRootPath(_ path: String) throws {
    var current = URL(fileURLWithPath: path).standardizedFileURL.path
    while true {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: current),
              let owner = attrs[.ownerAccountID] as? NSNumber,
              let permissions = attrs[.posixPermissions] as? NSNumber else {
            throw PAMStatus.openError
        }
        guard owner.uint32Value == 0, permissions.intValue & 0o022 == 0 else {
            throw PAMStatus.permissionDenied
        }
        if current == "/" { return }
        current = URL(fileURLWithPath: current).deletingLastPathComponent().path
    }
}

private func readConfiguration(service: String) throws -> [PAMConfigEntry] {
    let allowedServiceCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-")
    guard !service.isEmpty, service.unicodeScalars.allSatisfy(allowedServiceCharacters.contains) else {
        throw PAMStatus.serviceError
    }
    let environment = ProcessInfo.processInfo.environment
    let privileged = getuid() != geteuid() || getgid() != getegid()
    var configPaths: [(String, Bool)] = []
    if !privileged, let custom = environment["CDE_PAM_CONFIG"], !custom.isEmpty {
        configPaths.append((custom, false))
    }
    configPaths += [("/etc/pam.conf", true), ("/usr/dt/lib/security/pam.conf", true),
                    ("/usr/local/dt/lib/security/pam.conf", true)]
    if let installationTop = environment["CDE_INSTALLATION_TOP"], !installationTop.isEmpty {
        configPaths.append((URL(fileURLWithPath: installationTop)
            .appendingPathComponent("lib/security/pam.conf").path, true))
    }
    for (path, requireRoot) in configPaths where FileManager.default.fileExists(atPath: path) {
        if requireRoot { try requireTrustedRootPath(path) }
        let text = try String(contentsOfFile: path, encoding: .utf8)
        let entries = try PAMConfigurationParser.parse(text)
        if entries.contains(where: { $0.service == service || $0.service == "other" }) {
            return entries
        }
    }
    var serviceDirectories = ["/etc/pam.d", "/usr/dt/etc/pam.d", "/usr/local/dt/etc/pam.d"]
    if let installationTop = environment["CDE_INSTALLATION_TOP"], !installationTop.isEmpty {
        serviceDirectories.insert(URL(fileURLWithPath: installationTop)
            .appendingPathComponent("etc/pam.d").path, at: 0)
    }
    for directory in serviceDirectories {
        let perService = URL(fileURLWithPath: directory).appendingPathComponent(service).path
        guard FileManager.default.fileExists(atPath: perService) else { continue }
        if privileged || directory.hasPrefix("/etc/") || directory.hasPrefix("/usr/") {
            try requireTrustedRootPath(perService)
        }
        let text = try String(contentsOfFile: perService, encoding: .utf8)
        let normalized = text.components(separatedBy: .newlines).map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty || trimmed.hasPrefix("#") ? "" : "\(service) \(line)"
        }.joined(separator: "\n")
        return try PAMConfigurationParser.parse(normalized)
    }
    throw PAMStatus.openError
}

private func startConversation(_ source: UnsafePointer<pam_conv>?) -> PAMConversation? {
    guard let source else { return nil }
    let conv = source.pointee
    guard let callback = conv.conv else { return nil }
    let appData = conv.appdata_ptr
    return { messages in
        var nativeMessages: [pam_message] = messages.map { message in
            pam_message(msg_style: message.style.rawValue, msg: pamDuplicateCString(message.text))
        }
        defer { for index in nativeMessages.indices { if let p = nativeMessages[index].msg { free(p) } } }
        var pointers: [UnsafeMutablePointer<pam_message>?] = nativeMessages.map { message in
            let pointer = UnsafeMutablePointer<pam_message>.allocate(capacity: 1)
            pointer.initialize(to: message)
            return pointer
        }
        defer {
            for pointer in pointers {
                guard let pointer else { continue }
                pointer.deinitialize(count: 1)
                pointer.deallocate()
            }
        }
        var response: UnsafeMutablePointer<pam_response>?
        let code = pointers.withUnsafeMutableBufferPointer { buffer in
            callback(Int32(messages.count), buffer.baseAddress, &response, appData)
        }
        guard let response else { return nil }
        defer {
            for index in messages.indices { if let p = response[index].resp { free(p) } }
            free(response)
        }
        guard code == PAMStatus.success.rawValue else { return nil }
        return messages.indices.map { index in
            PAMResponse(text: response[index].resp.map { String(cString: UnsafePointer($0)) },
                        status: response[index].resp_retcode)
        }
    }
}

private func invokeLegacyConversation(_ state: PAMCDEContext, _ messages: [PAMMessage],
                                     appData: UnsafeMutableRawPointer?) throws -> [PAMResponse] {
    guard let convAddress = state.item(PAMItem.conversation.rawValue) else {
        throw PAMStatus.systemError
    }
    let conv = convAddress.assumingMemoryBound(to: pam_conv.self).pointee
    guard let callback = conv.conv else { throw PAMStatus.conversationError }
    let nativeMessages = messages.map { message in
        pam_message(msg_style: message.style.rawValue, msg: pamDuplicateCString(message.text))
    }
    defer { for message in nativeMessages { if let p = message.msg { free(p) } } }
    var pointers: [UnsafeMutablePointer<pam_message>?] = nativeMessages.map { message in
        let pointer = UnsafeMutablePointer<pam_message>.allocate(capacity: 1)
        pointer.initialize(to: message)
        return pointer
    }
    defer {
        for pointer in pointers {
            guard let pointer else { continue }
            pointer.deinitialize(count: 1)
            pointer.deallocate()
        }
    }

    var response: UnsafeMutablePointer<pam_response>?
    let result = pointers.withUnsafeMutableBufferPointer { buffer in
        callback(Int32(messages.count), buffer.baseAddress, &response, appData)
    }
    guard let response else { throw PAMStatus(rawValue: result) ?? .conversationError }
    defer {
        for index in messages.indices { if let pointer = response[index].resp { free(pointer) } }
        free(response)
    }
    guard result == PAMStatus.success.rawValue else {
        throw PAMStatus(rawValue: result) ?? .conversationError
    }
    return messages.indices.map { index in
        PAMResponse(text: response[index].resp.map { String(cString: UnsafePointer($0)) },
                    status: response[index].resp_retcode)
    }
}

private func legacyMessageRows(_ rows: UnsafeRawPointer?, count: Int32) throws -> [String] {
    let maximumMessages = 32
    let rowSize = 512
    guard count > 0, count <= maximumMessages, let rows else { throw PAMStatus.symbolError }
    let bytes = rows.assumingMemoryBound(to: CChar.self)
    return (0..<Int(count)).map { index in
        let row = UnsafeBufferPointer(start: bytes.advanced(by: index * rowSize), count: rowSize)
        return String(decoding: row.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

@_cdecl("__pam_display_msg")
public func swift_pam_display_msg(_ handle: OpaquePointer?, _ style: Int32, _ count: Int32,
                                 _ rows: UnsafeRawPointer?, _ appData: UnsafeMutableRawPointer?) -> Int32 {
    guard let state = context(handle), let messageStyle = PAMMessageStyle(rawValue: style) else {
        return PAMStatus.systemError.rawValue
    }
    do {
        let messages = try legacyMessageRows(rows, count: count).map {
            PAMMessage(style: messageStyle, text: $0)
        }
        _ = try invokeLegacyConversation(state, messages, appData: appData)
        return PAMStatus.success.rawValue
    } catch let status as PAMStatus { return status.rawValue }
    catch { return PAMStatus.conversationError.rawValue }
}

@_cdecl("__pam_get_input")
public func swift_pam_get_input(_ handle: OpaquePointer?, _ style: Int32, _ count: Int32,
                                _ rows: UnsafeRawPointer?, _ appData: UnsafeMutableRawPointer?,
                                _ output: UnsafeMutablePointer<UnsafeMutablePointer<pam_response>?>?) -> Int32 {
    guard let output else { return PAMStatus.systemError.rawValue }
    output.pointee = nil
    guard let state = context(handle), let messageStyle = PAMMessageStyle(rawValue: style) else {
        return PAMStatus.systemError.rawValue
    }
    do {
        let messages = try legacyMessageRows(rows, count: count).map {
            PAMMessage(style: messageStyle, text: $0)
        }
        let responses = try invokeLegacyConversation(state, messages, appData: appData)
        let byteCount = responses.count * MemoryLayout<pam_response>.stride
        guard let allocation = malloc(byteCount) else { return PAMStatus.bufferError.rawValue }
        let response = allocation.bindMemory(to: pam_response.self, capacity: responses.count)
        for index in responses.indices {
            let text = responses[index].text.flatMap(pamDuplicateCString)
            if responses[index].text != nil && text == nil {
                for initialized in 0..<index {
                    if let previous = response[initialized].resp { free(previous) }
                }
                free(allocation)
                return PAMStatus.bufferError.rawValue
            }
            response.advanced(by: index).initialize(to: pam_response(resp: text,
                                                                      resp_retcode: responses[index].status))
        }
        output.pointee = response
        return PAMStatus.success.rawValue
    } catch let status as PAMStatus { return status.rawValue }
    catch { return PAMStatus.conversationError.rawValue }
}

@_cdecl("__pam_free_resp")
public func swift_pam_free_resp(_ count: Int32, _ response: UnsafeMutablePointer<pam_response>?) {
    guard let response else { return }
    if count > 0 && count <= 32 {
        for index in 0..<Int(count) {
            if let text = response[index].resp {
                var cursor = text
                while cursor.pointee != 0 {
                    cursor.pointee = 0
                    cursor = cursor.advanced(by: 1)
                }
                free(text)
            }
        }
    }
    free(response)
}

@_cdecl("__pam_get_authtok")
public func swift_pam_get_authtok(_ handle: OpaquePointer?, _ source: Int32, _ item: Int32,
                                 _ length: Int32, _ prompt: UnsafePointer<CChar>?,
                                 _ output: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32 {
    guard let output else { return PAMStatus.systemError.rawValue }
    output.pointee = nil
    guard let state = context(handle) else { return PAMStatus.systemError.rawValue }
    guard length >= 0, length < 512 else { return PAMStatus.bufferError.rawValue }

    let token: String
    if source == 2 { // PAM_HANDLE
        guard item == PAMItem.authToken.rawValue || item == PAMItem.oldAuthToken.rawValue else {
            return PAMStatus.symbolError.rawValue
        }
        guard let pointer = state.item(item)?.assumingMemoryBound(to: CChar.self), pointer.pointee != 0 else {
            return PAMStatus.success.rawValue
        }
        token = String(cString: pointer)
    } else if source == 1 { // PAM_PROMPT
        guard item == 0 || item == PAMItem.authToken.rawValue || item == PAMItem.oldAuthToken.rawValue else {
            return PAMStatus.symbolError.rawValue
        }
        let text = prompt.map(String.init(cString:)) ?? "password: "
        do {
            let response = try invokeLegacyConversation(state, [
                PAMMessage(style: .promptEchoOff, text: text)
            ], appData: nil)[0]
            guard response.status == 0, let value = response.text else {
                return PAMStatus.conversationError.rawValue
            }
            token = String(value.prefix(Int(length)))
            if item != 0, state.item(item) == nil {
                let result = token.withCString { state.setString(item, $0) }
                guard result == PAMStatus.success.rawValue else { return result }
            }
        } catch let status as PAMStatus { return status.rawValue }
        catch { return PAMStatus.conversationError.rawValue }
    } else {
        return PAMStatus.symbolError.rawValue
    }

    guard let buffer = calloc(Int(length) + 1, MemoryLayout<CChar>.size)?.assumingMemoryBound(to: CChar.self) else {
        return PAMStatus.bufferError.rawValue
    }
    token.withCString { source in
        _ = strncpy(buffer, source, Int(length))
    }
    buffer[Int(length)] = 0
    output.pointee = buffer
    return PAMStatus.success.rawValue
}

@_cdecl("__pam_get_i18n_msg")
public func swift_pam_get_i18n_msg(_ handle: OpaquePointer?, _ file: UnsafeMutablePointer<CChar>?,
                                   _ set: Int32, _ message: Int32,
                                   _ fallback: UnsafeMutablePointer<CChar>?) -> UnsafeMutablePointer<CChar>? {
    fallback
}

@_cdecl("pam_start")
public func swift_pam_start(_ serviceName: UnsafePointer<CChar>?, _ user: UnsafePointer<CChar>?,
                            _ conversation: UnsafePointer<pam_conv>?,
                            _ output: UnsafeMutablePointer<OpaquePointer?>?) -> Int32 {
    guard let output else { return PAMStatus.systemError.rawValue }
    output.pointee = nil
    guard let serviceName else { return PAMStatus.systemError.rawValue }
    let service = String(cString: serviceName)
    guard !service.isEmpty else { return PAMStatus.serviceError.rawValue }
    do {
        let config = try readConfiguration(service: service)
        let raw = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)
        let handle = OpaquePointer(raw)
        let initialUser = user.map(String.init(cString:))
        let state = PAMCDEContext(handle: handle, service: service, user: initialUser,
                                  conversation: startConversation(conversation), config: config)
        let serviceCString = pamDuplicateCString(service)
        guard let serviceCString else { raw.deallocate(); return PAMStatus.bufferError.rawValue }
        state.values[PAMItem.service.rawValue] = PAMNativeValue(pointer: UnsafeMutableRawPointer(serviceCString),
                                                                size: service.utf8.count + 1, release: { free($0) })
        if let initialUser {
            let userCString = pamDuplicateCString(initialUser)
            guard let userCString else {
                state.values.removeAll(); raw.deallocate(); return PAMStatus.bufferError.rawValue
            }
            state.values[PAMItem.user.rawValue] = PAMNativeValue(pointer: UnsafeMutableRawPointer(userCString),
                                                                 size: initialUser.utf8.count + 1, release: { free($0) })
        }
        let convResult = state.setConversation(conversation.map { UnsafeRawPointer($0) })
        guard convResult == PAMStatus.success.rawValue else {
            state.values.removeAll(); raw.deallocate(); return convResult
        }
        pamContextsLock.lock(); pamContexts[UInt(bitPattern: raw)] = state; pamContextsLock.unlock()
        output.pointee = handle
        return PAMStatus.success.rawValue
    } catch let status as PAMStatus { return status.rawValue }
    catch { return PAMStatus.serviceError.rawValue }
}

@_cdecl("pam_end")
public func swift_pam_end(_ handle: OpaquePointer?, _ status: Int32) -> Int32 {
    guard let handle else { return PAMStatus.systemError.rawValue }
    let key = UInt(bitPattern: UnsafeRawPointer(handle))
    pamContextsLock.lock(); let state = pamContexts[key]; pamContextsLock.unlock()
    guard let state else { return PAMStatus.systemError.rawValue }
    state.transaction.end(status: PAMStatus(rawValue: status) ?? .abort)
    state.closeModules()
    pamContextsLock.lock(); pamContexts.removeValue(forKey: key); pamContextsLock.unlock()
    state.values.removeAll()
    UnsafeMutableRawPointer(handle).deallocate()
    return PAMStatus.success.rawValue
}

@_cdecl("pam_set_item")
public func swift_pam_set_item(_ handle: OpaquePointer?, _ type: Int32, _ item: UnsafeRawPointer?) -> Int32 {
    guard let state = context(handle) else { return PAMStatus.systemError.rawValue }
    if type == PAMItem.conversation.rawValue { return state.setConversation(item) }
    guard let key = PAMItem(rawValue: type), key != .conversation else { return PAMStatus.symbolError.rawValue }
    return state.setString(type, item?.assumingMemoryBound(to: CChar.self))
}

@_cdecl("pam_get_item")
public func swift_pam_get_item(_ handle: OpaquePointer?, _ type: Int32,
                               _ output: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let output else { return PAMStatus.systemError.rawValue }
    output.pointee = nil
    guard let state = context(handle) else { return PAMStatus.systemError.rawValue }
    guard PAMItem(rawValue: type) != nil else { return PAMStatus.symbolError.rawValue }
    output.pointee = state.item(type)
    return PAMStatus.success.rawValue
}

@_cdecl("pam_get_user")
public func swift_pam_get_user(_ handle: OpaquePointer?, _ output: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?,
                               _ prompt: UnsafePointer<CChar>?) -> Int32 {
    guard let output else { return PAMStatus.systemError.rawValue }; output.pointee = nil
    guard let state = context(handle) else { return PAMStatus.systemError.rawValue }
    do {
        let user = try state.transaction.getUser(prompt: prompt.map(String.init(cString:)))
        let setStatus = user.withCString { state.setString(PAMItem.user.rawValue, $0) }
        guard setStatus == PAMStatus.success.rawValue else { return setStatus }
        output.pointee = state.item(PAMItem.user.rawValue)?.assumingMemoryBound(to: CChar.self)
        return output.pointee == nil ? PAMStatus.systemError.rawValue : PAMStatus.success.rawValue
    } catch let status as PAMStatus { return status.rawValue }
    catch { return PAMStatus.conversationError.rawValue }
}

@_cdecl("pam_set_data")
public func swift_pam_set_data(_ handle: OpaquePointer?, _ name: UnsafePointer<CChar>?,
                               _ data: UnsafeRawPointer?,
                               _ cleanup: (@convention(c) (OpaquePointer?, UnsafeMutableRawPointer?, Int32) -> Void)?) -> Int32 {
    guard let state = context(handle), let name else { return PAMStatus.systemError.rawValue }
    let key = String(cString: name)
    do {
        try state.transaction.setModuleData(PAMDataBox(pointer: data.map { UnsafeMutableRawPointer(mutating: $0) }, cleanup: cleanup), name: key) { value, status in
            guard let box = value as? PAMDataBox else { return }
            box.cleanup?(handle, box.pointer, status.rawValue)
        }
        return PAMStatus.success.rawValue
    } catch let status as PAMStatus { return status.rawValue }
    catch { return PAMStatus.systemError.rawValue }
}

@_cdecl("pam_get_data")
public func swift_pam_get_data(_ handle: OpaquePointer?, _ name: UnsafePointer<CChar>?,
                               _ output: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let output else { return PAMStatus.systemError.rawValue }; output.pointee = nil
    guard let state = context(handle), let name else { return PAMStatus.systemError.rawValue }
    do {
        let box = try state.transaction.moduleData(named: String(cString: name)) as! PAMDataBox
        output.pointee = box.pointer
        return PAMStatus.success.rawValue
    } catch let status as PAMStatus { return status.rawValue }
    catch { return PAMStatus.noModuleData.rawValue }
}

@_cdecl("pam_strerror")
public func swift_pam_strerror(_ handle: OpaquePointer?, _ error: Int32) -> UnsafeMutablePointer<CChar>? {
    guard error >= 0, Int(error) < pamErrorPointers.count else { return pamUnknownErrorPointer }
    return pamErrorPointers[Int(error)]
}

@_cdecl("pam_authenticate") public func swift_pam_authenticate(_ handle: OpaquePointer?, _ flags: Int32) -> Int32 {
    runPAM(handle, operation: .authenticate, flags: flags)
}
@_cdecl("pam_setcred") public func swift_pam_setcred(_ handle: OpaquePointer?, _ flags: Int32) -> Int32 {
    runPAM(handle, operation: .setCredentials, flags: flags)
}
@_cdecl("pam_acct_mgmt") public func swift_pam_acct_mgmt(_ handle: OpaquePointer?, _ flags: Int32) -> Int32 {
    runPAM(handle, operation: .accountManagement, flags: flags)
}
@_cdecl("pam_open_session") public func swift_pam_open_session(_ handle: OpaquePointer?, _ flags: Int32) -> Int32 {
    runPAM(handle, operation: .openSession, flags: flags)
}
@_cdecl("pam_close_session") public func swift_pam_close_session(_ handle: OpaquePointer?, _ flags: Int32) -> Int32 {
    runPAM(handle, operation: .closeSession, flags: flags)
}
@_cdecl("pam_chauthtok") public func swift_pam_chauthtok(_ handle: OpaquePointer?, _ flags: Int32) -> Int32 {
    guard let state = context(handle) else { return PAMStatus.systemError.rawValue }
    let stack = PAMStack(service: state.service, entries: state.config, resolver: state)
    return stack.changeAuthToken(in: state.transaction, flags: flags).rawValue
}

private func runPAM(_ handle: OpaquePointer?, operation: PAMOperation, flags: Int32) -> Int32 {
    guard let state = context(handle) else { return PAMStatus.systemError.rawValue }
    return PAMStack(service: state.service, entries: state.config, resolver: state)
        .run(operation, flags: flags, in: state.transaction).rawValue
}
