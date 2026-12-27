// Порт на dtlogin/sysauth.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public protocol UserDatabase {
    /// getpwnam
    func passwd(named name: String) -> PasswdEntry?
    /// getspnam(name)->sp_pwdp, nil ако няма запис в shadow
    func shadowHash(named name: String) -> String?
}
