import CLogin
import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

final class UnixModule: PAMModule {
    private let accounts: UnixAccounts
    private let today: Int
    private static let helper = "/usr/sbin/unix_chkpwd"

    init(accounts: UnixAccounts = .system, today: Int = time(nil) / 86400) {
        self.accounts = accounts
        self.today = today
    }

    func invoke(_ operation: PAMOperation, flags: Int32, in transaction: PAMTransaction,
                arguments: [String]) -> PAMStatus {
        do {
            switch operation {
            case .authenticate: return try authenticate(flags, transaction, arguments)
            case .setCredentials: return .success
            case .accountManagement: return try checkAccount(flags, transaction)
            case .openSession, .closeSession:
                let user = transaction.string(.user) ?? ""
                transaction.log(LOG_INFO, "session \(operation == .openSession ? "opened" : "closed") for user \(user)")
                return .success
            case .preliminaryPasswordChange, .updatePassword:
                return try changePassword(operation, flags, transaction, arguments)
            }
        } catch {
            return (error as? PAMStatus) ?? .systemError
        }
    }

    // MARK: вход

    private func authenticate(_ flags: Int32, _ transaction: PAMTransaction, _ arguments: [String]) throws -> PAMStatus {
        if !arguments.contains("nodelay") { transaction.requestDelay(2_000_000) }
        let user = try transaction.getUser()
        let account = accounts.find(user)
        let allowsEmpty = arguments.contains("nullok") && flags & PAMFlags.disallowNullAuthToken == 0
        if let account, account.hash == "", allowsEmpty { return .success }

        var password = transaction.string(.authToken)
        if password != nil, arguments.contains("try_first_pass"),
           check(password!, account, allowsEmpty: allowsEmpty, transaction) != .success {
            _ = transaction.set(.authToken, nil)
            password = nil
        }
        let entered = try password ?? transaction.getAuthToken()
        let status = check(entered, account, allowsEmpty: allowsEmpty, transaction)
        if status != .success {
            transaction.log(LOG_NOTICE, "authentication failure; tty=\(transaction.string(.tty) ?? "") "
                + "rhost=\(transaction.string(.remoteHost) ?? "") user=\(account == nil ? "(unknown)" : user)")
        }
        return status
    }

    private func check(_ password: String, _ account: UnixAccount?, allowsEmpty: Bool,
                       _ transaction: PAMTransaction) -> PAMStatus {
        guard let account else {
            // Същата работа като за истински потребител, за да не личи кой съществува.
            _ = PasswordHash.make(password)
            return .userUnknown
        }
        guard let hash = account.hash else {
            return runHelper(user: account.name, mode: allowsEmpty ? "nullok" : "nonull", password: password)
        }
        return PasswordHash.matches(password, hash: hash) ? .success : .authenticationError
    }

    /// Паролата на самия потребител без root (заключен екран): setgid помощникът
    /// на Linux-PAM чете /etc/shadow вместо нас.
    private func runHelper(user: String, mode: String, password: String?) -> PAMStatus {
        guard access(Self.helper, X_OK) == 0 else { return .authInfoUnavailable }
        var input: [Int32] = [-1, -1]
        guard pipe(&input) == 0 else { return .authInfoUnavailable }
        for fd in input { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
        defer { for fd in input where fd >= 0 { close(fd) } }

        #if os(Linux)
        var actions = posix_spawn_file_actions_t()
        #else
        var actions: posix_spawn_file_actions_t?   // a pointer on the BSDs
        #endif
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, input[0], 0)
        posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)

        // Програмата може да чака децата си сама; тук изходният код е нужен.
        let previous = signal(SIGCHLD, SIG_DFL)
        let previousPipe = signal(SIGPIPE, SIG_IGN)
        defer { _ = signal(SIGCHLD, previous); _ = signal(SIGPIPE, previousPipe) }

        let buffers = [Self.helper, user, mode].map { PAMBuffer($0) }
        var argv: [UnsafeMutablePointer<CChar>?] = buffers.map(\.pointer) + [nil]
        var environment: [UnsafeMutablePointer<CChar>?] = [nil]
        var pid: pid_t = 0
        let spawned = withExtendedLifetime(buffers) {
            posix_spawn(&pid, Self.helper, &actions, nil, &argv, &environment)
        }
        guard spawned == 0 else { return .authInfoUnavailable }
        close(input[0]); input[0] = -1
        if let password {
            let secret = PAMBuffer(password)
            _ = c_modutil_write(input[1], secret.pointer, Int32(strlen(secret.pointer) + 1))
        }
        close(input[1]); input[1] = -1

        var status: Int32 = 0
        while waitpid(pid, &status, 0) == -1 {
            if errno != EINTR { return .authInfoUnavailable }
        }
        guard status & 0x7F == 0 else { return .authInfoUnavailable }
        return PAMStatus(rawValue: (status >> 8) & 0xFF) ?? .authInfoUnavailable
    }

    // MARK: срок на акаунта

    private func checkAccount(_ flags: Int32, _ transaction: PAMTransaction) throws -> PAMStatus {
        guard let account = accounts.find(try transaction.getUser()) else { return .userUnknown }
        if account.hash == nil { return runHelper(user: account.name, mode: "chkexpiry", password: nil) }
        guard let aging = account.aging else { return .success }
        func show(_ text: String, _ style: PAMMessageStyle) {
            if flags & PAMFlags.silent == 0 { transaction.show(text, style: style) }
        }

        if aging.expires >= 0, today >= aging.expires {
            show("Your account has expired; please contact your system administrator.", .error)
            return .accountExpired
        }
        if aging.lastChange == 0 {
            show("You are required to change your password immediately (administrator enforced).", .error)
            return .newAuthTokenRequired
        }
        guard aging.lastChange > 0, aging.maximum >= 0, today >= aging.lastChange else { return .success }
        let left = aging.lastChange + aging.maximum - today
        if left < 0 {
            if aging.inactive >= 0, -left > aging.inactive {
                show("Your account has expired; please contact your system administrator.", .error)
                return .authTokenExpired
            }
            show("You are required to change your password immediately (password expired).", .error)
            return .newAuthTokenRequired
        }
        if aging.warning >= 0, left <= aging.warning {
            show("Warning: your password will expire in \(left) day\(left == 1 ? "" : "s").", .information)
        }
        return .success
    }

    // MARK: смяна на парола

    private func changePassword(_ operation: PAMOperation, _ flags: Int32, _ transaction: PAMTransaction,
                                _ arguments: [String]) throws -> PAMStatus {
        let user = try transaction.getUser()
        guard let account = accounts.find(user) else { return .userUnknown }
        // Root сменя чужда парола без старата, но не и когато сам влиза с изтекла.
        let needsCurrent = getuid() != 0 || flags & PAMFlags.changeExpiredAuthToken != 0

        if operation == .preliminaryPasswordChange {
            guard geteuid() == 0 || accounts.passwdFile != nil else {
                transaction.log(LOG_ERR, "only root can write \(accounts.shadowFile)")
                return .authTokenError
            }
            if flags & PAMFlags.changeExpiredAuthToken != 0, let aging = account.aging, !Self.isExpired(aging, today) {
                return .success
            }
            guard needsCurrent, account.hash != "" else { return .success }
            if getuid() != 0, let aging = account.aging, aging.minimum > 0, today < aging.lastChange + aging.minimum {
                transaction.show("You must wait longer to change your password.", style: .error)
                return .authTokenError
            }
            let current = try transaction.getAuthToken(.oldAuthToken)
            let status = check(current, account, allowsEmpty: false, transaction)
            if status != .success { _ = transaction.set(.oldAuthToken, nil) }
            return status
        }

        if flags & PAMFlags.changeExpiredAuthToken != 0, let aging = account.aging, !Self.isExpired(aging, today) {
            return .success
        }
        let token = try transaction.getAuthToken()
        if let problem = Self.weakness(of: token, user: user, old: transaction.string(.oldAuthToken),
                                       enforced: getuid() != 0 || needsCurrent) {
            transaction.show(problem, style: .error)
            _ = transaction.set(.authToken, nil)
            return .authTokenError
        }
        guard let hash = PasswordHash.make(token) else { return .authTokenError }
        let status = accounts.store(hash: hash, for: user, today: today)
        if status == .success { transaction.log(LOG_NOTICE, "password changed for \(user)") }
        return status
    }

    static func isExpired(_ aging: UnixAccount.Aging, _ today: Int) -> Bool {
        aging.lastChange == 0
            || (aging.lastChange > 0 && aging.maximum >= 0 && today > aging.lastChange + aging.maximum)
    }

    /// Проверките на CDE модула: дължина, повторение и името на потребителя.
    static func weakness(of password: String, user: String, old: String?, enforced: Bool) -> String? {
        if password.isEmpty { return "No password has been supplied." }
        guard enforced else { return nil }
        if password == old { return "The password has not been changed." }
        if password.count < 6 { return "You must choose a longer password." }
        let lower = password.lowercased()
        if lower.contains(user.lowercased()) || lower == String(user.lowercased().reversed()) {
            return "The password is too similar to the user name."
        }
        return nil
    }
}
