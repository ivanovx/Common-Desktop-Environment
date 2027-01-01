// Порт на dtlogin/sysauth.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public protocol ProcessCredentials {
    func changeDirectory(_ path: String) -> Bool
    func setGroup(_ gid: gid_t) -> Bool
    func setEffectiveUser(_ uid: uid_t) -> Bool
    func setUser(_ uid: uid_t) -> Bool
    func initGroups(user: String, gid: gid_t) -> Bool
}
