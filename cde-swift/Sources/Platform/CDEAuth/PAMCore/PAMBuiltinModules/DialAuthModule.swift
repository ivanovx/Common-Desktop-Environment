import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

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
