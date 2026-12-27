// Порт на dtlogin/sysauth.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public final class ShadowAuthenticator: Authenticator {
    public static let maxAttempts = 3          // MAXATTEMPTS

    private let users: UserDatabase
    private let hasher: PasswordHasher
    private let credentials: ProcessCredentials
    private let logger: Logger
    private var loginAttempts = 0              // static login_attempts

    public init(users: UserDatabase = SystemUserDatabase(), hasher: PasswordHasher = SystemCrypt(),
                credentials: ProcessCredentials = SystemProcessCredentials(),
                logger: Logger = .shared) {
        self.users = users
        self.hasher = hasher
        self.credentials = credentials
        self.logger = logger
    }

    /// Audit(): в общия вариант само връща euid на root.
    private func audit(_ message: String) {
        if !credentials.setEffectiveUser(0) {
            logger.error("\(String(cString: strerror(errno)))\n")
        }
    }

    public func authenticate(display d: ManagedDisplay, name: String?, password: String?)
        -> LoginResult
    {
        guard let name = name else { return .invalid }
        let suppliedPassword = password
        let passwd = password ?? ""

        var entry = users.passwd(named: name)
        if var p = entry, let shadow = users.shadowHash(named: name) {
            p.passwd = shadow          // Linux: pw_passwd = sp_pwdp
            entry = p
        }

        var matches = false
        if let p = entry, !name.isEmpty {
            // strcmp(crypt(passwd, pw_passwd), pw_passwd); NULL от crypt = несъвпадение
            matches = hasher.crypt(passwd, salt: p.passwd) == p.passwd
        }
        guard matches, let p = entry else {
            // WriteBtmp(name) е празна функция
            loginAttempts += 1
            if loginAttempts % Self.maxAttempts == 0 {
                audit(" Failed login (bailout)")
            }
            return suppliedPassword != nil ? .invalid : .challenge
        }

        // PasswordAged(p) връща винаги FALSE
        if !credentials.changeDirectory(p.dir) {
            audit(" attempted to login - no home directory")
            return .home
        }
        if !credentials.setGroup(p.gid) {
            audit(" attempted to login - bad group id")
            return .badGID
        }
        if !credentials.setEffectiveUser(p.uid) {
            audit(" attempted to login - bad user id")
            return .badUID
        }
        audit(" Successful login")
        return .ok
    }
}
