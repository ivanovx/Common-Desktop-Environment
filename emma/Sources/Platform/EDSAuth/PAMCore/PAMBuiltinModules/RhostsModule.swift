import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Доверие по /etc/hosts.equiv и ~/.rhosts.
final class RhostsModule: PAMModule {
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
