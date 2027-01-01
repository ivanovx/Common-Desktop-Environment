import CLogin
import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

struct UnixAccount {
    /// Полетата на /etc/shadow в дни; -1 значи "не е зададено".
    struct Aging { var lastChange = -1, minimum = -1, maximum = -1, warning = -1, inactive = -1, expires = -1 }
    var name: String
    var uid: uid_t
    /// nil, ако процесът няма право да го прочете.
    var hash: String?
    var aging: Aging?
}
