#if canImport(Glibc)
import Glibc
#endif

// FreeBSD's pthread_mutex_t is a pointer, and the functions take a
// pointer to an optional one.
#if os(FreeBSD) || os(OpenBSD)
private typealias MutexStorage = pthread_mutex_t?
#else
private typealias MutexStorage = pthread_mutex_t
#endif

/// A mutex. NSLock without Foundation, which the login programs do not load.
public final class Lock: @unchecked Sendable {
    private let mutex = UnsafeMutablePointer<MutexStorage>.allocate(capacity: 1)

    public init() { pthread_mutex_init(mutex, nil) }

    deinit {
        pthread_mutex_destroy(mutex)
        mutex.deallocate()
    }

    public func withLock<T>(_ body: () throws -> T) rethrows -> T {
        pthread_mutex_lock(mutex)
        defer { pthread_mutex_unlock(mutex) }
        return try body()
    }
}
