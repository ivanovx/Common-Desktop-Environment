import Dispatch
import Foundation

/// Work off the main thread for programs that then stay idle for hours.
///
/// The global queues, concurrent queues, `concurrentPerform` and `Task` make
/// libdispatch start a thread that wakes every second for the rest of the
/// process. Serial queues do not, so every job here has one of its own.
public enum BackgroundWork {
    /// More threads decode images hardly faster, and each keeps memory.
    private static let maximumWorkers = 4

    public static func run(qos: DispatchQoS = .utility, _ body: @escaping () -> Void) {
        DispatchQueue(label: "cde.work", qos: qos).async(execute: body)
    }

    public static func run(after delay: Double, _ body: @escaping () -> Void) {
        DispatchQueue(label: "cde.work").asyncAfter(deadline: .now() + delay, execute: body)
    }

    /// Calls `body` with 0..<count, spread over some cores, and returns when
    /// all calls did. The calling thread works too.
    public static func parallel(_ count: Int, _ body: (Int) -> Void) {
        let workers = min(count, maximumWorkers, ProcessInfo.processInfo.activeProcessorCount)
        guard workers > 1 else { return (0..<max(0, count)).forEach(body) }
        let next = Counter()
        // The caller guarantees that the calls are independent.
        withoutActuallyEscaping(body) { body in
            nonisolated(unsafe) let body = body
            let group = DispatchGroup()
            let work: @Sendable () -> Void = {
                while case let index = next.take(), index < count { body(index) }
            }
            for _ in 1..<workers {
                DispatchQueue(label: "cde.work.parallel", qos: .userInitiated).async(group: group, execute: work)
            }
            work()
            group.wait()
        }
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0

        func take() -> Int {
            lock.withLock {
                defer { value += 1 }
                return value
            }
        }
    }
}
