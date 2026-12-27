// Порт на dtlogin/verify.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public struct SystemGroupDatabase: GroupDatabase {
    public init() {}
    public func allGroups() -> [GroupEntry] {
        setgrent()
        defer { endgrent() }
        var out: [GroupEntry] = []
        while let g = getgrent() {
            var members: [String] = []
            if var m = g.pointee.gr_mem {
                while let name = m.pointee {
                    members.append(String(cString: name))
                    m += 1
                }
            }
            let name = g.pointee.gr_name.map { String(cString: $0) } ?? ""
            out.append(GroupEntry(gid: g.pointee.gr_gid, name: name, members: members))
        }
        return out
    }
}
