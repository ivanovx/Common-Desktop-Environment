import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// При /etc/nologin влиза само root; съдържанието на файла се показва.
final class NologinModule: PAMModule {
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
