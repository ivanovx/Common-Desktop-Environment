import Foundation

public enum PAMConfigurationParser {
    /// Parses the classic CDE/Solaris `service type control module args...` format.
    public static func parse(_ text: String) throws -> [PAMConfigEntry] {
        var result: [PAMConfigEntry] = []
        for (offset, rawLine) in text.components(separatedBy: .newlines).enumerated() {
            let lineNumber = offset + 1
            let tokens = try tokenize(rawLine, line: lineNumber)
            guard !tokens.isEmpty else { continue }
            guard tokens.count >= 4 else {
                throw PAMConfigurationError(line: lineNumber, reason: "expected service, type, control, and module path")
            }
            guard let type = PAMModuleType(rawValue: tokens[1].lowercased()) else {
                throw PAMConfigurationError(line: lineNumber, reason: "unknown module type '\(tokens[1])'")
            }
            let control: PAMControl
            switch tokens[2].lowercased() {
            case "required": control = .required
            case "requisite": control = .requisite
            case "sufficient": control = .sufficient
            case "optional": control = .optional
            default:
                guard tokens[2].hasPrefix("[") && tokens[2].hasSuffix("]") else {
                    throw PAMConfigurationError(line: lineNumber, reason: "unknown control '\(tokens[2])'")
                }
                control = try parseExtendedControl(tokens[2], line: lineNumber)
            }
            result.append(PAMConfigEntry(service: tokens[0], type: type, control: control,
                                         modulePath: tokens[3], arguments: Array(tokens.dropFirst(4)),
                                         line: lineNumber))
        }
        return result
    }

    /// Uses service-specific entries when present for the requested type, with `other` fallback.
    public static func entries(for service: String, type: PAMModuleType,
                               in entries: [PAMConfigEntry]) -> [PAMConfigEntry] {
        let specific = entries.filter { $0.service == service && $0.type == type }
        if !specific.isEmpty { return specific }
        return entries.filter { $0.service == "other" && $0.type == type }
    }

    private static func tokenize(_ line: String, line lineNumber: Int) throws -> [String] {
        var tokens: [String] = [], current = ""
        var quote: Character?, escaped = false, tokenStarted = false, inControl = false
        for character in line {
            if escaped { current.append(character); escaped = false; tokenStarted = true; continue }
            if character == "\\" { escaped = true; tokenStarted = true; continue }
            if let activeQuote = quote {
                if character == activeQuote { quote = nil } else { current.append(character) }
                tokenStarted = true
                continue
            }
            if character == "'" || character == "\"" { quote = character; tokenStarted = true; continue }
            if character == "#" { break }
            if character == "[" { inControl = true; current.append(character); tokenStarted = true; continue }
            if character == "]" { inControl = false; current.append(character); tokenStarted = true; continue }
            if character.isWhitespace && !inControl {
                if tokenStarted { tokens.append(current); current = ""; tokenStarted = false }
            } else { current.append(character); tokenStarted = true }
        }
        if escaped { current.append("\\") }
        if inControl { throw PAMConfigurationError(line: lineNumber, reason: "unterminated PAM bracket control") }
        if quote != nil { throw PAMConfigurationError(line: lineNumber, reason: "unterminated quoted argument") }
        if tokenStarted { tokens.append(current) }
        return tokens
    }

    private static func parseExtendedControl(_ token: String, line: Int) throws -> PAMControl {
        var actions: [Int32: PAMControlAction] = [:]
        var fallback: PAMControlAction = .bad
        let fields = token.dropFirst().dropLast().split(whereSeparator: \.isWhitespace)
        for field in fields {
            let pair = field.split(separator: "=", maxSplits: 1)
            guard pair.count == 2, let action = parseAction(String(pair[1])) else {
                throw PAMConfigurationError(line: line, reason: "invalid PAM bracket control '\(field)'")
            }
            let name = String(pair[0]).lowercased()
            if name == "default" { fallback = action; continue }
            guard let status = pamStatus(named: name) else {
                throw PAMConfigurationError(line: line, reason: "unknown PAM status '\(name)'")
            }
            actions[status.rawValue] = action
        }
        guard !fields.isEmpty else { throw PAMConfigurationError(line: line, reason: "empty PAM bracket control") }
        return .extended(actions, default: fallback)
    }

    private static func parseAction(_ value: String) -> PAMControlAction? {
        switch value.lowercased() {
        case "ok": return .ok
        case "done": return .done
        case "bad": return .bad
        case "die": return .die
        case "ignore": return .ignore
        case "reset": return .reset
        default:
            guard let jump = Int(value), jump >= 0 else { return nil }
            return .jump(jump)
        }
    }

    private static func pamStatus(named name: String) -> PAMStatus? {
        let names: [String: PAMStatus] = [
            "success": .success, "open_err": .openError, "symbol_err": .symbolError,
            "service_err": .serviceError, "system_err": .systemError, "buf_err": .bufferError,
            "conv_err": .conversationError, "perm_denied": .permissionDenied,
            "maxtries": .maxTries, "auth_err": .authenticationError,
            "new_authtok_reqd": .newAuthTokenRequired, "cred_insufficient": .credentialsInsufficient,
            "authinfo_unavail": .authInfoUnavailable, "user_unknown": .userUnknown,
            "cred_unavail": .credentialsUnavailable, "cred_expired": .credentialsExpired,
            "cred_err": .credentialsError, "acct_expired": .accountExpired,
            "authtok_expired": .authTokenExpired, "session_err": .sessionError,
            "authtok_err": .authTokenError, "authtok_recovery_err": .authTokenRecoveryError,
            "authtok_lock_busy": .authTokenLockBusy, "authtok_disable_aging": .authTokenAgingDisabled,
            "no_module_data": .noModuleData, "ignore": .ignore, "abort": .abort,
            "try_again": .tryAgain
        ]
        return names[name]
    }
}
