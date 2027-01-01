#if canImport(Glibc)
import Glibc
#endif

/// The write end of the pipe of `SignalWatcher`, for the signal handler:
/// a plain global, because a handler may not take locks or allocate.
nonisolated(unsafe) private var signalPipe: Int32 = -1

/// Turns signals into something to read, for a loop to handle as ordinary
/// work. A program has one at most.
///
/// The signals have a handler, so programs started with exec find them at
/// their defaults, and system calls start again after one.
public final class SignalWatcher {
    /// Readable when signals came.
    public let fileDescriptor: Int32

    public init(_ numbers: [Int32]) {
        precondition(signalPipe < 0, "one SignalWatcher for a program")
        var ends: [Int32] = [-1, -1]
        guard pipe(&ends) == 0 else { fatalError("no pipe for the signals: \(errno)") }
        for end in ends {
            _ = fcntl(end, F_SETFL, O_NONBLOCK)
            _ = fcntl(end, F_SETFD, FD_CLOEXEC)
        }
        fileDescriptor = ends[0]
        signalPipe = ends[1]
        for number in numbers {
            _ = signal(number) { number in
                let saved = errno
                var byte = UInt8(truncatingIfNeeded: number)
                _ = write(signalPipe, &byte, 1)
                errno = saved
            }
        }
    }

    /// Runs `handler` in `loop` with the number of each signal that comes.
    public convenience init(_ numbers: [Int32], on loop: SerialLoop, handler: @escaping (Int32) -> Void) {
        self.init(numbers)
        // The handlers stay for the rest of the program, and so does this.
        _ = loop.onRead(fileDescriptor) { while let number = self.next() { handler(number) } }
    }

    /// The number of the next signal that came, if any.
    public func next() -> Int32? {
        var number: UInt8 = 0
        return read(fileDescriptor, &number, 1) == 1 ? Int32(number) : nil
    }
}
