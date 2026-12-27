#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum TimedResult<T> {
    case completed(T)
    case timedOut
}
