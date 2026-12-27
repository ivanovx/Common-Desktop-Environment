// Порт на dtlogin/verify.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public struct GroupEntry: Equatable {
    public var gid: gid_t
    public var name: String
    public var members: [String]
    public init(gid: gid_t, name: String, members: [String]) {
        self.gid = gid; self.name = name; self.members = members
    }
}
