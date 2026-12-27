// Порт на dtlogin/sysauth.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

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
