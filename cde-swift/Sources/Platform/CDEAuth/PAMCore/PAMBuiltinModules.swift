import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Модулите, написани на Swift. `unix`, `dial_auth` и `rhosts_auth` са
/// пренесени от libs/pam/pam_modules; другите са кратките модули, без които
/// обичайните стекове не се записват.
enum PAMBuiltinModules {
    static func named(_ name: String) -> PAMModule? {
        switch name {
        case "unix": return UnixModule()
        case "dial_auth": return DialAuthModule()
        case "rhosts_auth", "rhosts": return RhostsModule()
        case "permit": return ConstantModule(.success)
        case "deny": return ConstantModule(.authenticationError)
        case "nologin": return NologinModule()
        case "rootok": return RootOKModule()
        default: return nil
        }
    }
}

private final class ConstantModule: PAMModule {
    let status: PAMStatus
    init(_ status: PAMStatus) { self.status = status }

    func invoke(_ operation: PAMOperation, flags: Int32, in transaction: PAMTransaction,
                arguments: [String]) -> PAMStatus {
        if status == .success { return .success }
        switch operation {
        case .authenticate: return .authenticationError
        case .setCredentials: return .credentialsError
        case .accountManagement: return .accountExpired
        case .openSession, .closeSession: return .sessionError
        case .preliminaryPasswordChange, .updatePassword: return .authTokenError
        }
    }
}

/// При /etc/nologin влиза само root; съдържанието на файла се показва.
private final class NologinModule: PAMModule {
    func invoke(_ operation: PAMOperation, flags: Int32, in transaction: PAMTransaction,
                arguments: [String]) -> PAMStatus {
        guard operation == .authenticate || operation == .accountManagement else { return .ignore }
        let given = arguments.first { $0.hasPrefix("file=") }.map { [String($0.dropFirst(5))] }
        guard let path = (given ?? ["/var/run/nologin", "/etc/nologin"]).first(where: fileExists) else {
            return arguments.contains("successok") ? .success : .ignore
        }
        let account = (try? transaction.getUser()).flatMap { getpwnam($0) }
        if let account, account.pointee.pw_uid == 0 { return .success }
        if flags & PAMFlags.silent == 0 {
            let text = (readText(path) ?? "").trimmed
            transaction.show(text.isEmpty ? "Logins are disabled." : text, style: .error)
        }
        return account == nil ? .userUnknown : .authenticationError
    }
}

private final class RootOKModule: PAMModule {
    func invoke(_ operation: PAMOperation, flags: Int32, in transaction: PAMTransaction,
                arguments: [String]) -> PAMStatus {
        switch operation {
        case .authenticate, .accountManagement, .preliminaryPasswordChange, .updatePassword:
            return getuid() == 0 ? .success : .authenticationError
        default: return .success
        }
    }
}

extension String {
    var trimmed: String {
        var text = self[...].drop { $0.isWhitespace }
        while text.last?.isWhitespace == true { text.removeLast() }
        return String(text)
    }
}

// MARK: rhosts_auth

/// Доверие по /etc/hosts.equiv и ~/.rhosts.
private final class RhostsModule: PAMModule {
    func invoke(_ operation: PAMOperation, flags: Int32, in transaction: PAMTransaction,
                arguments: [String]) -> PAMStatus {
        switch operation {
        case .setCredentials: return .success
        case .authenticate: break
        default: return .moduleUnknown
        }
        guard let user = transaction.string(.user), let account = getpwnam(user) else { return .userUnknown }
        // RHOST и RUSER ги няма при непознат отдалечен потребител.
        guard let remoteUser = transaction.string(.remoteUser), !remoteUser.isEmpty,
              let host = transaction.string(.remoteHost), !host.isEmpty else { return .authenticationError }
        let isRoot: Int32 = account.pointee.pw_uid == 0 ? 1 : 0
        return ruserok(host, isRoot, remoteUser, user) == 0 ? .success : .authenticationError
    }
}

// MARK: dial_auth

/// Втора парола за комутируемите линии: /etc/dialups изброява линиите, а
/// /etc/d_passwd дава паролата според обвивката на потребителя.
final class DialAuthModule: PAMModule {
    private let lines: String, passwords: String

    init(lines: String = "/etc/dialups", passwords: String = "/etc/d_passwd") {
        self.lines = lines
        self.passwords = passwords
    }

    func invoke(_ operation: PAMOperation, flags: Int32, in transaction: PAMTransaction,
                arguments: [String]) -> PAMStatus {
        switch operation {
        case .setCredentials: return .success
        case .authenticate: break
        default: return .moduleUnknown
        }
        do {
            let user = try transaction.getUser()
            guard let account = getpwnam(user) else { return .userUnknown }
            let shell = account.pointee.pw_shell.map { String(cString: $0) } ?? ""

            guard let dialups = readText(lines), let tty = transaction.string(.tty),
                  dialups.split(separator: "\n").contains(where: { $0.prefix { !$0.isWhitespace } == tty }),
                  let hash = Self.password(forShell: shell, in: readText(passwords)), !hash.isEmpty else {
                return .success
            }
            guard let answer = try transaction.converse([
                PAMMessage(style: .promptEchoOff, text: "Dialup Password: "),
            ])[0].text else { return .conversationError }
            return PasswordHash.matches(answer, hash: hash) ? .success : .authenticationError
        } catch {
            return (error as? PAMStatus) ?? .conversationError
        }
    }

    /// Редът за обвивката, а ако няма такъв, редът за /usr/bin/sh.
    static func password(forShell shell: String, in text: String?) -> String? {
        var fallback: String?
        for line in (text ?? "").split(separator: "\n") {
            let fields = line.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 2 else { continue }
            if fields[0] == shell { return fields[1] }
            if fields[0] == "/usr/bin/sh" { fallback = fields[1] }
        }
        return fallback
    }
}
