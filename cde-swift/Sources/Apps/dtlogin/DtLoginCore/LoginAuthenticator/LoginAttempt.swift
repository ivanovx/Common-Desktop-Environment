#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import PAMCore

public enum LoginAttempt {
    case success(LoginSession)
    case failure(String)
    /// Отказ от страна на потребителя: започва се отначало без съобщение.
    case cancelled
}
