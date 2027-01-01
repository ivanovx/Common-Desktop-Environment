// Порт на dtlogin/sysauth.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public struct SystemProcessCredentials: ProcessCredentials {
    public init() {}
    public func changeDirectory(_ path: String) -> Bool { chdir(path) == 0 }
    public func setGroup(_ gid: gid_t) -> Bool { setgid(gid) != -1 }
    public func setEffectiveUser(_ uid: uid_t) -> Bool { seteuid(uid) != -1 }
    public func setUser(_ uid: uid_t) -> Bool { setuid(uid) != -1 }
    public func initGroups(user: String, gid: gid_t) -> Bool { initgroups(user, gid) != -1 }
}
