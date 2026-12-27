#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// От чие име да върви процесът.
public struct ProcessIdentity: Equatable {
    public var user: String
    public var uid: uid_t
    public var gid: gid_t
    public init(user: String, uid: uid_t, gid: gid_t) {
        self.user = user; self.uid = uid; self.gid = gid
    }
    public init(_ entry: PasswdEntry) { self.init(user: entry.name, uid: entry.uid, gid: entry.gid) }

    /// Сваля правата окончателно. Вика се само в дете. Без `withGroups` остават
    /// наследените групи.
    func assume(withGroups: Bool = true) -> Bool {
        (!withGroups || initgroups(user, gid) == 0) && setgid(gid) == 0 && setuid(uid) == 0
            && (uid == 0 || setuid(0) != 0)
    }
}
