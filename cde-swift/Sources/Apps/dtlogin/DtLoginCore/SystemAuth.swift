// Порт на dtlogin/sysauth.c (общият вариант `generic` за Linux) и sysauth.h
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// ПОВЕДЕНИЕТО Е 1:1 С C КОДА, включително особеностите му:
//  - паролата се сравнява с обикновено == (не в постоянно време)
//  - няма забавяне при грешна парола; на всеки 3-ти неуспех се вика само Audit()
//  - не се проверяват изтичане на акаунта, възраст на паролата (PasswordAged
//    винаги връща FALSE) и /etc/nologin
//  - след успех: chdir(home), setgid(gid), seteuid(uid), после Audit() връща seteuid(0)
//  - ако паролата не е подадена (nil) и е грешна: VF_CHALLENGE, иначе VF_INVALID
// Единствените отклонения са там, където C сривава процеса: crypt() върху празна
// или невалидна сол връща NULL и strcmp(NULL, ...) е срив; тук това е "грешна парола".
//
// AIX (_AIX), Solaris (sun, solaris_authenticate), OpenBSD (getpwnam_shadow) и
// Sun Secure RPC клоновете не са портнати. getspnam() и crypt() се зареждат с
// dlsym, така че пакетът не зависи от <shadow.h>/<crypt.h> при компилация.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// VF_* от sysauth.h
public enum LoginResult: Int32, Equatable {
    case ok = 1, invalid, home, maxUsers, passwdAged, badUID, badGID
    case badAID, badAFlag, noLogin, badHostname, challenge, message
}

public protocol Authenticator {
    /// Authenticate(d, name, passwd, &msg)
    func authenticate(display d: ManagedDisplay, name: String?, password: String?) -> LoginResult
}

// MARK: потребители

public struct PasswdEntry: Equatable {
    public var name: String
    public var passwd: String
    public var uid: uid_t
    public var gid: gid_t
    public var dir: String
    public var shell: String
    public init(name: String, passwd: String, uid: uid_t, gid: gid_t, dir: String, shell: String) {
        self.name = name; self.passwd = passwd; self.uid = uid
        self.gid = gid; self.dir = dir; self.shell = shell
    }
}

public protocol UserDatabase {
    /// getpwnam
    func passwd(named name: String) -> PasswdEntry?
    /// getspnam(name)->sp_pwdp, nil ако няма запис в shadow
    func shadowHash(named name: String) -> String?
}

public protocol PasswordHasher {
    /// crypt(3); nil при грешка
    func crypt(_ password: String, salt: String) -> String?
}

public protocol ProcessCredentials {
    func changeDirectory(_ path: String) -> Bool
    func setGroup(_ gid: gid_t) -> Bool
    func setEffectiveUser(_ uid: uid_t) -> Bool
    func setUser(_ uid: uid_t) -> Bool
    func initGroups(user: String, gid: gid_t) -> Bool
}

// MARK: истински реализации

enum SystemLibc {
    typealias GetSpnam = @convention(c) (UnsafePointer<CChar>) -> UnsafeMutableRawPointer?
    typealias Crypt = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>)
        -> UnsafeMutablePointer<CChar>?

    static let getspnam: GetSpnam? = lookup("getspnam", libraries: [])
    static let crypt: Crypt? = lookup("crypt", libraries: ["libcrypt.so.1", "libcrypt.so.2", "libcrypt.so.5", "libcrypt.so"])

    private static func lookup<T>(_ symbol: String, libraries: [String]) -> T? {
        var handles: [UnsafeMutableRawPointer?] = [dlopen(nil, RTLD_NOW)]
        for lib in libraries { handles.append(dlopen(lib, RTLD_NOW)) }
        for case let handle? in handles {
            if let sym = dlsym(handle, symbol) { return unsafeBitCast(sym, to: T.self) }
        }
        return nil
    }

    /// sp_pwdp е вторият указател в struct spwd (след sp_namp).
    static func shadowPassword(_ name: String) -> String? {
        guard let f = getspnam, let raw = f(name) else { return nil }
        let offset = MemoryLayout<UnsafeMutablePointer<CChar>?>.stride
        guard let p = raw.load(fromByteOffset: offset, as: UnsafeMutablePointer<CChar>?.self)
        else { return nil }
        return String(cString: p)
    }
}

public struct SystemUserDatabase: UserDatabase {
    public init() {}

    public func passwd(named name: String) -> PasswdEntry? {
        guard let p = getpwnam(name) else { return nil }
        func text(_ s: UnsafeMutablePointer<CChar>?) -> String { s.map { String(cString: $0) } ?? "" }
        return PasswdEntry(name: text(p.pointee.pw_name), passwd: text(p.pointee.pw_passwd),
                           uid: p.pointee.pw_uid, gid: p.pointee.pw_gid,
                           dir: text(p.pointee.pw_dir), shell: text(p.pointee.pw_shell))
    }

    public func shadowHash(named name: String) -> String? { SystemLibc.shadowPassword(name) }
}

public struct SystemCrypt: PasswordHasher {
    public init() {}
    public func crypt(_ password: String, salt: String) -> String? {
        guard let f = SystemLibc.crypt, let result = f(password, salt) else { return nil }
        return String(cString: result)
    }
}

public struct SystemProcessCredentials: ProcessCredentials {
    public init() {}
    public func changeDirectory(_ path: String) -> Bool { chdir(path) == 0 }
    public func setGroup(_ gid: gid_t) -> Bool { setgid(gid) != -1 }
    public func setEffectiveUser(_ uid: uid_t) -> Bool { seteuid(uid) != -1 }
    public func setUser(_ uid: uid_t) -> Bool { setuid(uid) != -1 }
    public func initGroups(user: String, gid: gid_t) -> Bool { initgroups(user, gid) != -1 }
}

// MARK: Authenticate (generic)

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
