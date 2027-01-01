// Порт на dtlogin/verify.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public struct VerifyInfo: Equatable {
    public var uid: Int
    public var groups: [gid_t]
    public var argv: [String]
    public var userEnviron: ProcessEnvironment
    public var systemEnviron: ProcessEnvironment
}
