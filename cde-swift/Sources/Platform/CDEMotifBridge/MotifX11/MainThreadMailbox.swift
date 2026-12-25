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

/// Hands results from background work back to the X thread.
///
/// Xlib, the window tables and all WM state are confined to the thread that
/// runs X11EventLoop. Worker threads never touch them: they `post` a closure,
/// which writes one byte to a self-pipe. The event loop polls the pipe next
/// to the X connection and runs the closures in order on the X thread.
public final class MainThreadMailbox: @unchecked Sendable {
    private let mutex = UnsafeMutablePointer<MutexStorage>.allocate(capacity: 1)
    private var pending: [() -> Void] = []
    /// Swapped with `pending` on drain, so neither array reallocates once warm.
    private var running: [() -> Void] = []
    private var readDescriptor: Int32 = -1
    private var writeDescriptor: Int32 = -1

    public init() {
        pthread_mutex_init(mutex, nil)
        var descriptors: [Int32] = [-1, -1]
        if pipe(&descriptors) == 0 {
            readDescriptor = descriptors[0]
            writeDescriptor = descriptors[1]
            for descriptor in descriptors {
                let flags = fcntl(descriptor, F_GETFL)
                _ = fcntl(descriptor, F_SETFL, flags | O_NONBLOCK)
                _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
            }
        }
    }

    deinit {
        if readDescriptor >= 0 { close(readDescriptor) }
        if writeDescriptor >= 0 { close(writeDescriptor) }
        pthread_mutex_destroy(mutex)
        mutex.deallocate()
    }

    /// Descriptor the event loop polls for POLLIN.
    public var fileDescriptor: Int32? { readDescriptor >= 0 ? readDescriptor : nil }

    /// Thread-safe: queue `work` to run on the X thread.
    public func post(_ work: @escaping () -> Void) {
        pthread_mutex_lock(mutex)
        let wasEmpty = pending.isEmpty
        pending.append(work)
        pthread_mutex_unlock(mutex)
        guard wasEmpty, writeDescriptor >= 0 else { return }
        var byte: UInt8 = 1
        _ = write(writeDescriptor, &byte, 1)
    }

    /// X thread only: run every queued closure.
    public func drain() {
        if readDescriptor >= 0 {
            withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 64) { buffer in
                while read(readDescriptor, buffer.baseAddress, buffer.count) > 0 {}
            }
        }
        pthread_mutex_lock(mutex)
        swap(&pending, &running)
        pthread_mutex_unlock(mutex)
        for item in running { item() }
        running.removeAll(keepingCapacity: true)
    }
}
