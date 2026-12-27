// Порт на dtlogin/sysauth.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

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
