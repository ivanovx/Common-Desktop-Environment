// Порт на dtlogin/auth.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public struct UserAuthContext {
    public var home: String?            // HOME от userEnviron
    public var userAuthDir: String?     // userAuthDir на дисплея (за резервния файл)
    public var uid: uid_t
    public var gid: gid_t               // groups[0]
    public init(home: String?, userAuthDir: String?, uid: uid_t, gid: gid_t) {
        self.home = home
        self.userAuthDir = userAuthDir
        self.uid = uid
        self.gid = gid
    }
}
