import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// Hands results from background work back to the X thread.
///
/// Xlib, the window tables and all WM state are confined to the thread that
/// runs X11EventLoop. Worker threads never touch them: they `post` a closure,
/// which writes one byte to a self-pipe. The event loop polls the pipe next
/// to the X connection and runs the closures in order on the X thread.
public final class MainThreadMailbox {
    private let lock = NSLock()
    private var pending: [() -> Void] = []
    private var readDescriptor: Int32 = -1
    private var writeDescriptor: Int32 = -1

    public init() {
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
    }

    /// Descriptor the event loop polls for POLLIN.
    public var fileDescriptor: Int32? { readDescriptor >= 0 ? readDescriptor : nil }

    /// Thread-safe: queue `work` to run on the X thread.
    public func post(_ work: @escaping () -> Void) {
        lock.lock()
        let wasEmpty = pending.isEmpty
        pending.append(work)
        lock.unlock()
        guard wasEmpty, writeDescriptor >= 0 else { return }
        var byte: UInt8 = 1
        _ = write(writeDescriptor, &byte, 1)
    }

    /// X thread only: run every queued closure.
    public func drain() {
        if readDescriptor >= 0 {
            var buffer = [UInt8](repeating: 0, count: 64)
            while read(readDescriptor, &buffer, buffer.count) > 0 {}
        }
        lock.lock()
        let work = pending
        pending.removeAll()
        lock.unlock()
        for item in work { item() }
    }
}
