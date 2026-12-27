// Модулът `unix`: парола, срок на акаунта и смяна на парола по /etc/shadow.
// Пренесен от libs/pam/pam_modules/unix за Linux. Няма NIS и NIS+: такива
// потребители се виждат през NSS, но паролата им не се сменя оттук.

import CLogin
import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// MARK: crypt

enum PasswordHash {
    private typealias Crypt = @convention(c) (PAMCString, PAMCString) -> UnsafeMutablePointer<CChar>?
    private typealias Gensalt = @convention(c) (PAMCString?, UInt, PAMCString?, Int32) -> UnsafeMutablePointer<CChar>?

    /// libcrypt се отваря при нужда, за да не иска пакета си при компилация.
    private static func symbol<T>(_ name: String) -> T? {
        for library in ["libcrypt.so.1", "libcrypt.so.2", "libcrypt.so.5", "libcrypt.so"] {
            if let handle = dlopen(library, RTLD_NOW), let address = dlsym(handle, name) {
                return unsafeBitCast(address, to: T.self)
            }
        }
        return dlsym(nil, name).map { unsafeBitCast($0, to: T.self) }
    }
    private static let crypt: Crypt? = symbol("crypt")
    private static let gensalt: Gensalt? = symbol("crypt_gensalt")

    static func matches(_ password: String, hash: String) -> Bool {
        // Заключените пароли започват с '!' или '*' и не са хеш на нищо.
        guard !hash.isEmpty, hash.first != "!", hash.first != "*",
              let crypt, let result = crypt(password, hash) else { return false }
        let computed = UnsafeBufferPointer(start: result, count: strlen(result))
        let expected = Array(hash.utf8)
        guard computed.count == expected.count else { return false }
        var difference: UInt8 = 0
        for index in expected.indices { difference |= UInt8(bitPattern: computed[index]) ^ expected[index] }
        return difference == 0
    }

    /// Нов хеш по подразбиращия се метод на libcrypt (yescrypt), иначе SHA-512.
    static func make(_ password: String) -> String? {
        guard let crypt else { return nil }
        let salt: String
        if let gensalt, let made = gensalt(nil, 0, nil, 0) {
            salt = String(cString: made)
        } else {
            let alphabet = Array("./0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
            var random = SystemRandomNumberGenerator()
            salt = "$6$" + String((0..<16).map { _ in alphabet.randomElement(using: &random)! }) + "$"
        }
        guard let result = crypt(password, salt) else { return nil }
        let hash = String(cString: result)
        return hash.hasPrefix("*") ? nil : hash
    }
}

// MARK: акаунти

struct UnixAccount {
    /// Полетата на /etc/shadow в дни; -1 значи "не е зададено".
    struct Aging { var lastChange = -1, minimum = -1, maximum = -1, warning = -1, inactive = -1, expires = -1 }
    var name: String
    var uid: uid_t
    /// nil, ако процесът няма право да го прочете.
    var hash: String?
    var aging: Aging?
}

/// Откъде се четат акаунтите; пътищата се подменят в тестовете.
struct UnixAccounts {
    var passwdFile: String?
    var shadowFile = "/etc/shadow"

    static let system = UnixAccounts()

    /// BSD: хешът и сроковете са в master.passwd, който getpwnam() чете за root.
    #if os(Linux)
    private static let usesMasterPasswd = false
    #else
    private static let usesMasterPasswd = true
    #endif

    func find(_ name: String) -> UnixAccount? {
        var account: UnixAccount
        if let passwdFile {
            guard let fields = Self.fields(of: name, in: passwdFile), fields.count >= 4, let uid = uid_t(fields[2]) else {
                return nil
            }
            account = UnixAccount(name: name, uid: uid, hash: fields[1])
        } else {
            guard let entry = getpwnam(name)?.pointee else { return nil }
            account = UnixAccount(name: name, uid: entry.pw_uid, hash: entry.pw_passwd.map { String(cString: $0) })
        }
        guard account.hash == "x" || account.hash?.hasPrefix("##") == true || account.hash == "*"
                || (Self.usesMasterPasswd && passwdFile == nil) else { return account }

        if passwdFile != nil {
            guard let fields = Self.fields(of: name, in: shadowFile), fields.count >= 8 else { return account }
            func number(_ index: Int) -> Int { Int(fields[index]) ?? -1 }
            account.hash = fields[1]
            account.aging = .init(lastChange: number(2), minimum: number(3), maximum: number(4),
                                  warning: number(5), inactive: number(6), expires: number(7))
        } else if let entry = getspnam(name)?.pointee {
            account.hash = entry.sp_pwdp.map { String(cString: $0) }
            account.aging = .init(lastChange: entry.sp_lstchg, minimum: entry.sp_min, maximum: entry.sp_max,
                                  warning: entry.sp_warn, inactive: entry.sp_inact, expires: entry.sp_expire)
            // Без root на мястото на хеша стои "*".
            if Self.usesMasterPasswd && geteuid() != 0 { account.hash = nil }
        } else if geteuid() != 0 {
            account.hash = nil
        }
        return account
    }

    static func fields(of name: String, in file: String) -> [String]? {
        readText(file)?.split(separator: "\n").first { $0.hasPrefix(name + ":") }?
            .split(separator: ":", omittingEmptySubsequences: false).map(String.init)
    }

    /// Записва нов хеш и днешна дата в shadow файла, с нов файл и rename.
    func store(hash: String, for name: String, today: Int) -> PAMStatus {
        let isSystem = passwdFile == nil
        if isSystem && Self.usesMasterPasswd {
            return storeWithPW(hash: hash, for: name, mustChangeAt: Int(cde_next_password_change(name)))
        }
        if isSystem {
            guard lckpwdf() == 0 else { return .authTokenLockBusy }
        }
        defer { if isSystem { ulckpwdf() } }

        var info = stat()
        guard stat(shadowFile, &info) == 0, let text = readText(shadowFile) else { return .authTokenError }
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let index = lines.firstIndex(where: { $0.hasPrefix(name + ":") }) else { return .userUnknown }
        var fields = lines[index].split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard fields.count >= 3 else { return .authTokenError }
        fields[1] = hash
        fields[2] = String(today)
        lines[index] = fields.joined(separator: ":")

        let temporary = shadowFile + ".cde-new"
        unlink(temporary)
        let fd = open(temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return .authTokenError }
        let bytes = Array(lines.joined(separator: "\n").utf8)
        let written = bytes.withUnsafeBytes { buffer in
            c_modutil_write(fd, buffer.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(buffer.count))
        }
        let complete = Int(written) == bytes.count && fchown(fd, info.st_uid, info.st_gid) == 0
            && fchmod(fd, info.st_mode & 0o7777) == 0 && fsync(fd) == 0
        guard close(fd) == 0, complete, rename(temporary, shadowFile) == 0 else {
            unlink(temporary)
            return .authTokenError
        }
        return .success
    }
}

extension UnixAccounts {
    /// pw(8) на FreeBSD заключва и обновява master.passwd и базите му. Хешът
    /// минава през тръба, за да не се вижда в списъка с процеси.
    func storeWithPW(hash: String, for name: String, mustChangeAt date: Int, program: String = "/usr/sbin/pw") -> PAMStatus {
        guard access(program, X_OK) == 0 else { return .authTokenError }
        // Процесът може да чака децата си сам; тук изходният код е нужен.
        let previous = signal(SIGCHLD, SIG_DFL)
        let previousPipe = signal(SIGPIPE, SIG_IGN)
        defer { _ = signal(SIGCHLD, previous); _ = signal(SIGPIPE, previousPipe) }
        return cpam_store_with_pw(program, name, String(date), hash) == 0 ? .success : .authTokenError
    }
}

// MARK: модулът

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
