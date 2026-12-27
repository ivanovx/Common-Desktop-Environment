#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum EndResult: Equatable, Sendable {
    case sent
    /// It ended by itself before that.
    case gone
    case wrongPassword
    /// sudo knows the password but does not let this user be root.
    case notAllowed
    case failed(String)
}
