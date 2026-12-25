// Функциите на libpam за C програми и модули, със сигнатурите на Linux-PAM.

import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public typealias PAMCString = UnsafePointer<CChar>
private let systemError = PAMStatus.systemError.rawValue
private let success = PAMStatus.success.rawValue

private func status(of body: () throws -> Void) -> Int32 {
    do {
        try body()
        return success
    } catch {
        return ((error as? PAMStatus) ?? .systemError).rawValue
    }
}

// MARK: начало и край

private func start(_ service: PAMCString?, _ user: PAMCString?, _ conversation: UnsafePointer<pam_conv>?,
                   _ loader: PAMConfigurationLoader, _ output: UnsafeMutablePointer<OpaquePointer?>?) -> Int32 {
    guard let output else { return systemError }
    output.pointee = nil
    guard let service, let conversation else { return systemError }
    return status {
        let transaction = try PAMTransaction(service: String(cString: service),
                                             user: user.map { String(cString: $0) }, loader: loader)
        transaction.conversation.pointee = conversation.pointee
        LiveTransactions.own(transaction)
        output.pointee = transaction.handle
    }
}

@_cdecl("pam_start")
public func c_pam_start(_ service: PAMCString?, _ user: PAMCString?, _ conversation: UnsafePointer<pam_conv>?,
                        _ output: UnsafeMutablePointer<OpaquePointer?>?) -> Int32 {
    start(service, user, conversation, .system(), output)
}

@_cdecl("pam_start_confdir")
public func c_pam_start_confdir(_ service: PAMCString?, _ user: PAMCString?, _ conversation: UnsafePointer<pam_conv>?,
                                _ directory: PAMCString?, _ output: UnsafeMutablePointer<OpaquePointer?>?) -> Int32 {
    let loader = directory.map { PAMConfigurationLoader(directories: [String(cString: $0)]) } ?? .system()
    return start(service, user, conversation, loader, output)
}

@_cdecl("pam_end")
public func c_pam_end(_ handle: OpaquePointer?, _ code: Int32) -> Int32 {
    guard let transaction = LiveTransactions.find(handle), transaction.running == nil else { return systemError }
    transaction.end(rawStatus: code)
    _ = LiveTransactions.disown(transaction.handle)
    return success
}

// MARK: операции

private func run(_ handle: OpaquePointer?, _ body: (PAMTransaction) -> PAMStatus) -> Int32 {
    LiveTransactions.find(handle).map { body($0).rawValue } ?? systemError
}

@_cdecl("pam_authenticate")
public func c_pam_authenticate(_ handle: OpaquePointer?, _ flags: Int32) -> Int32 {
    run(handle) { $0.authenticate(flags: flags) }
}
@_cdecl("pam_setcred")
public func c_pam_setcred(_ handle: OpaquePointer?, _ flags: Int32) -> Int32 {
    run(handle) { $0.setCredentials(flags: flags) }
}
@_cdecl("pam_acct_mgmt")
public func c_pam_acct_mgmt(_ handle: OpaquePointer?, _ flags: Int32) -> Int32 {
    run(handle) { $0.accountManagement(flags: flags) }
}
@_cdecl("pam_open_session")
public func c_pam_open_session(_ handle: OpaquePointer?, _ flags: Int32) -> Int32 {
    run(handle) { $0.openSession(flags: flags) }
}
@_cdecl("pam_close_session")
public func c_pam_close_session(_ handle: OpaquePointer?, _ flags: Int32) -> Int32 {
    run(handle) { $0.closeSession(flags: flags) }
}
@_cdecl("pam_chauthtok")
public func c_pam_chauthtok(_ handle: OpaquePointer?, _ flags: Int32) -> Int32 {
    run(handle) { $0.changeAuthToken(flags: flags) }
}

// MARK: елементи

@_cdecl("pam_set_item")
public func c_pam_set_item(_ handle: OpaquePointer?, _ type: Int32, _ value: UnsafeRawPointer?) -> Int32 {
    guard let transaction = LiveTransactions.find(handle) else { return systemError }
    switch type {
    case PAM_CONV:
        guard let value else { return PAMStatus.permissionDenied.rawValue }
        transaction.conversation.pointee = value.assumingMemoryBound(to: pam_conv.self).pointee
        return success
    case PAM_FAIL_DELAY:
        transaction.failDelayCallback = value.map { UnsafeMutableRawPointer(mutating: $0) }
        return success
    case PAM_XAUTHDATA:
        transaction.setXauthData(value?.assumingMemoryBound(to: pam_xauth_data.self))
        return success
    default:
        // Паролите са само за модулите.
        guard let item = PAMItem(rawValue: type), !item.isSecret || transaction.running != nil else {
            return PAMStatus.badItem.rawValue
        }
        return transaction.set(item, buffer: value.map {
            PAMBuffer(copying: $0.assumingMemoryBound(to: CChar.self))
        }).rawValue
    }
}

@_cdecl("pam_get_item")
public func c_pam_get_item(_ handle: OpaquePointer?, _ type: Int32,
                           _ output: UnsafeMutablePointer<UnsafeRawPointer?>?) -> Int32 {
    guard let transaction = LiveTransactions.find(handle) else { return systemError }
    guard let output else { return PAMStatus.permissionDenied.rawValue }
    output.pointee = nil
    switch type {
    case PAM_CONV: output.pointee = UnsafeRawPointer(transaction.conversation)
    case PAM_FAIL_DELAY: output.pointee = transaction.failDelayCallback.map { UnsafeRawPointer($0) }
    case PAM_XAUTHDATA: output.pointee = transaction.xauthData.map { UnsafeRawPointer($0) }
    default:
        guard let item = PAMItem(rawValue: type), !item.isSecret || transaction.running != nil else {
            return PAMStatus.badItem.rawValue
        }
        output.pointee = transaction.pointer(item).map { UnsafeRawPointer($0) }
    }
    return success
}

@_cdecl("pam_get_user")
public func c_pam_get_user(_ handle: OpaquePointer?, _ output: UnsafeMutablePointer<PAMCString?>?,
                           _ prompt: PAMCString?) -> Int32 {
    guard let transaction = LiveTransactions.find(handle), let output else { return systemError }
    output.pointee = nil
    return status {
        _ = try transaction.getUser(prompt: prompt.map { String(cString: $0) })
        output.pointee = transaction.pointer(.user).map { UnsafePointer($0) }
    }
}

private func getToken(_ handle: OpaquePointer?, _ item: Int32, _ output: UnsafeMutablePointer<PAMCString?>?,
                      _ prompt: PAMCString?, verify: Bool?) -> Int32 {
    guard let transaction = LiveTransactions.find(handle), let output,
          let item = PAMItem(rawValue: item), item.isSecret else { return systemError }
    output.pointee = nil
    return status {
        _ = try transaction.getAuthToken(item, prompt: prompt.map { String(cString: $0) }, verify: verify)
        output.pointee = transaction.pointer(item).map { UnsafePointer($0) }
    }
}

@_cdecl("pam_get_authtok")
public func c_pam_get_authtok(_ handle: OpaquePointer?, _ item: Int32, _ output: UnsafeMutablePointer<PAMCString?>?,
                              _ prompt: PAMCString?) -> Int32 {
    getToken(handle, item, output, prompt, verify: nil)
}

@_cdecl("pam_get_authtok_noverify")
public func c_pam_get_authtok_noverify(_ handle: OpaquePointer?, _ output: UnsafeMutablePointer<PAMCString?>?,
                                       _ prompt: PAMCString?) -> Int32 {
    getToken(handle, PAM_AUTHTOK, output, prompt, verify: false)
}

/// Иска повторение на паролата, получена от pam_get_authtok_noverify.
@_cdecl("pam_get_authtok_verify")
public func c_pam_get_authtok_verify(_ handle: OpaquePointer?, _ output: UnsafeMutablePointer<PAMCString?>?,
                                     _ prompt: PAMCString?) -> Int32 {
    guard let transaction = LiveTransactions.find(handle), let output,
          let token = transaction.string(.authToken) else { return systemError }
    output.pointee = nil
    return status {
        do {
            try transaction.confirm(token)
        } catch {
            _ = transaction.set(.authToken, nil)
            throw error
        }
        output.pointee = transaction.pointer(.authToken).map { UnsafePointer($0) }
    }
}

// MARK: данни на модулите

public typealias PAMCleanup = @convention(c) (OpaquePointer?, UnsafeMutableRawPointer?, Int32) -> Void

@_cdecl("pam_set_data")
public func c_pam_set_data(_ handle: OpaquePointer?, _ name: PAMCString?, _ data: UnsafeMutableRawPointer?,
                           _ cleanup: PAMCleanup?) -> Int32 {
    guard let transaction = LiveTransactions.find(handle), transaction.running != nil, let name else {
        return systemError
    }
    transaction.setData(String(cString: name), data, cleanup: cleanup.map { cleanup in
        { pointer, code in cleanup(handle, pointer, code) }
    })
    return success
}

@_cdecl("pam_get_data")
public func c_pam_get_data(_ handle: OpaquePointer?, _ name: PAMCString?,
                           _ output: UnsafeMutablePointer<UnsafeRawPointer?>?) -> Int32 {
    guard let transaction = LiveTransactions.find(handle), let name, let output else { return systemError }
    guard let data = transaction.data(String(cString: name)) else { return PAMStatus.noModuleData.rawValue }
    output.pointee = data.map { UnsafeRawPointer($0) }
    return success
}

// MARK: среда

@_cdecl("pam_putenv")
public func c_pam_putenv(_ handle: OpaquePointer?, _ assignment: PAMCString?) -> Int32 {
    guard let transaction = LiveTransactions.find(handle) else { return PAMStatus.abort.rawValue }
    guard let assignment else { return PAMStatus.permissionDenied.rawValue }
    return transaction.putEnvironment(String(cString: assignment)).rawValue
}

@_cdecl("pam_getenv")
public func c_pam_getenv(_ handle: OpaquePointer?, _ name: PAMCString?) -> PAMCString? {
    guard let transaction = LiveTransactions.find(handle), let name else { return nil }
    return transaction.environmentValue(String(cString: name)).map { UnsafePointer($0) }
}

@_cdecl("pam_getenvlist")
public func c_pam_getenvlist(_ handle: OpaquePointer?) -> UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>? {
    guard let list = LiveTransactions.find(handle)?.environmentList,
          let memory = calloc(list.count + 1, MemoryLayout<UnsafeMutablePointer<CChar>?>.stride) else { return nil }
    let result = memory.bindMemory(to: UnsafeMutablePointer<CChar>?.self, capacity: list.count + 1)
    for (index, entry) in list.enumerated() { result[index] = strdup(entry) }
    return result
}

// MARK: друго

private let errorTexts = PAMStatus.allCases.map { PAMBuffer($0.message) }
private let unknownErrorText = PAMBuffer("Unknown PAM error")

@_cdecl("pam_strerror")
public func c_pam_strerror(_ handle: OpaquePointer?, _ code: Int32) -> PAMCString? {
    UnsafePointer(errorTexts.indices.contains(Int(code)) ? errorTexts[Int(code)].pointer : unknownErrorText.pointer)
}

@_cdecl("pam_fail_delay")
public func c_pam_fail_delay(_ handle: OpaquePointer?, _ microseconds: UInt32) -> Int32 {
    guard let transaction = LiveTransactions.find(handle) else { return systemError }
    transaction.requestDelay(microseconds)
    return success
}

@_cdecl("cpam_log")
public func c_cpam_log(_ handle: OpaquePointer?, _ priority: Int32, _ text: PAMCString?) {
    guard let text else { return }
    if let transaction = LiveTransactions.find(handle) {
        transaction.log(priority, String(cString: text))
    } else {
        logToSystem(priority, String(cString: text))
    }
}

@_cdecl("cpam_prompt")
public func c_cpam_prompt(_ handle: OpaquePointer?, _ style: Int32,
                          _ output: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?, _ text: PAMCString?) -> Int32 {
    guard let transaction = LiveTransactions.find(handle), let text else { return systemError }
    return status {
        let answer = try transaction.converse([PAMMessage(style: style, text: String(cString: text))])[0]
        if let output { output.pointee = answer.text.flatMap { strdup($0) } }
    }
}

// MARK: помощните функции на CDE модулите

/// Текстовете са редове от по PAM_MAX_MSG_SIZE байта.
private func messages(_ rows: UnsafeRawPointer?, count: Int32, style: Int32) throws -> [PAMMessage] {
    guard count > 0, count <= PAM_MAX_NUM_MSG, let rows else { throw PAMStatus.systemError }
    return (0..<Int(count)).map { index in
        let row = UnsafeRawBufferPointer(start: rows + index * Int(PAM_MAX_MSG_SIZE), count: Int(PAM_MAX_MSG_SIZE))
        return PAMMessage(style: style, text: String(decoding: row.prefix { $0 != 0 }, as: UTF8.self))
    }
}

@_cdecl("__pam_display_msg")
public func c_pam_display_msg(_ handle: OpaquePointer?, _ style: Int32, _ count: Int32, _ rows: UnsafeRawPointer?,
                              _ appData: UnsafeMutableRawPointer?) -> Int32 {
    guard let transaction = LiveTransactions.find(handle) else { return systemError }
    return status {
        _ = try transaction.converse(messages(rows, count: count, style: style),
                                     appData: appData ?? transaction.conversation.pointee.appdata_ptr)
    }
}

@_cdecl("__pam_get_input")
public func c_pam_get_input(_ handle: OpaquePointer?, _ style: Int32, _ count: Int32, _ rows: UnsafeRawPointer?,
                            _ appData: UnsafeMutableRawPointer?,
                            _ output: UnsafeMutablePointer<UnsafeMutablePointer<pam_response>?>?) -> Int32 {
    guard let transaction = LiveTransactions.find(handle), let output else { return systemError }
    output.pointee = nil
    return status {
        let answers = try transaction.converse(messages(rows, count: count, style: style),
                                               appData: appData ?? transaction.conversation.pointee.appdata_ptr)
        guard let memory = calloc(answers.count, MemoryLayout<pam_response>.stride) else { throw PAMStatus.bufferError }
        let responses = memory.bindMemory(to: pam_response.self, capacity: answers.count)
        for index in answers.indices { responses[index].resp = answers[index].text.flatMap { strdup($0) } }
        output.pointee = responses
    }
}

@_cdecl("__pam_free_resp")
public func c_pam_free_resp(_ count: Int32, _ responses: UnsafeMutablePointer<pam_response>?) {
    if let responses { freeResponses(responses, count: Int(max(0, min(count, PAM_MAX_NUM_MSG)))) }
}

/// source: 1 = PAM_PROMPT (пита и запомня), 2 = PAM_HANDLE (само вече въведената).
@_cdecl("__pam_get_authtok")
public func c_cde_pam_get_authtok(_ handle: OpaquePointer?, _ source: Int32, _ type: Int32, _ length: Int32,
                                  _ prompt: PAMCString?,
                                  _ output: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32 {
    guard let transaction = LiveTransactions.find(handle), let output else { return systemError }
    output.pointee = nil
    let item = PAMItem(rawValue: type).flatMap { $0.isSecret ? $0 : nil }
    guard item != nil || (type == 0 && source == 1) else { return PAMStatus.badItem.rawValue }
    guard length >= 0, length < PAM_MAX_RESP_SIZE else { return PAMStatus.bufferError.rawValue }
    return status {
        let token: String
        switch source {
        case 2:
            guard let stored = item.flatMap(transaction.string) else { return }
            token = stored
        case 1:
            let text = prompt.map { String(cString: $0) } ?? "Password: "
            guard let answer = try transaction.converse([PAMMessage(style: .promptEchoOff, text: text)])[0].text else {
                throw PAMStatus.conversationError
            }
            token = String(decoding: answer.utf8.prefix(Int(length)), as: UTF8.self)
            if let item, transaction.string(item) == nil { _ = transaction.set(item, token) }
        default: throw PAMStatus.systemError
        }
        output.pointee = strdup(token)
    }
}

/// Каталозите с преводи на CDE модулите не се пренасят: винаги е резервният текст.
@_cdecl("__pam_get_i18n_msg")
public func c_pam_get_i18n_msg(_ handle: OpaquePointer?, _ file: UnsafeMutablePointer<CChar>?, _ set: Int32,
                               _ number: Int32, _ fallback: UnsafeMutablePointer<CChar>?) -> UnsafeMutablePointer<CChar>? {
    fallback
}
