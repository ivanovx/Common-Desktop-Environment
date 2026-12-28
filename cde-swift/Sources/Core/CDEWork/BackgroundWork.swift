import Dispatch
#if canImport(Glibc)
import Glibc
#endif

/// Work off the main thread for programs that then stay idle for hours.
///
/// The global queues, concurrent queues, `concurrentPerform` and `Task` make
/// libdispatch start a thread that wakes every second for the rest of the
/// process. The threads here end with their work.
///
/// One program uses at most: its X thread, `maximumHelpers` threads for
/// computing, `maximumJobs` for `run`, and the few `dedicated` ones. They
/// come when there is work and go afterwards.
public enum BackgroundWork {
    /// Threads that help the callers of `parallel`, together: with the
    /// caller one for each core. More than four decode images hardly
    /// faster, and each keeps memory.
    static let maximumHelpers = max(1, min(sysconf(Int32(_SC_NPROCESSORS_ONLN)), 4)) - 1
    /// Jobs of `run` at a time. They mostly wait for files and commands, so
    /// this does not follow the cores: one that hangs must not stop the rest.
    static let maximumJobs = 4

    private static let jobs = JobQueue(limit: maximumJobs)
    private static let timers = SerialLoop()
    private static let helpers = Slots(count: maximumHelpers)

    /// Runs `body` off the main thread, after earlier jobs when many wait.
    /// For work with an end; what waits for another job needs `dedicated`.
    public static func run(_ body: @escaping () -> Void) {
        jobs.add(body)
    }

    public static func run(after delay: Double, _ body: @escaping () -> Void) {
        timers.after(delay) { WorkerThread.start(body) }
    }

    /// Runs `body` at once on a thread of its own: for event loops, and for
    /// work that waits for other work.
    public static func dedicated(_ body: @escaping () -> Void) {
        WorkerThread.start(body)
    }

    /// Calls `body` with 0..<count, spread over some cores, and returns when
    /// all calls did. The calling thread works too, and alone when the
    /// helpers are busy elsewhere. Whoever is free takes the next index, so
    /// one slow call does not hold up the others.
    public static func parallel(_ count: Int, _ body: (Int) -> Void) {
        let taken = helpers.take(min(count - 1, maximumHelpers))
        guard taken > 0 else { return (0..<max(0, count)).forEach(body) }
        let next = Counter()
        // The caller guarantees that the calls are independent.
        withoutActuallyEscaping(body) { body in withUnsafePointer(to: body) { body in
            // A thread lives on a little after its last call; with a pointer
            // it does not keep `body` for that time, which would be fatal.
            nonisolated(unsafe) let body = body
            let group = DispatchGroup()
            let work: @Sendable () -> Void = {
                while case let index = next.take(), index < count { body.pointee(index) }
            }
            for _ in 0..<taken {
                group.enter()
                WorkerThread.start {
                    work()
                    helpers.give(1)
                    group.leave()
                }
            }
            work()
            group.wait()
        } }
    }

    /// Runs jobs in order, at most `limit` at a time.
    private final class JobQueue: @unchecked Sendable {
        private let limit: Int
        private let lock = Lock()
        private var waiting: [() -> Void] = []
        private var running = 0

        init(limit: Int) { self.limit = limit }

        func add(_ job: @escaping () -> Void) {
            let startsWorker = lock.withLock {
                waiting.append(job)
                guard running < limit else { return false }
                running += 1
                return true
            }
            guard startsWorker else { return }
            WorkerThread.start { [self] in
                while let job = next() { job() }
            }
        }

        /// The next job, or nil: then the worker that asked is done.
        private func next() -> (() -> Void)? {
            lock.withLock {
                guard !waiting.isEmpty else {
                    running -= 1
                    return nil
                }
                return waiting.removeFirst()
            }
        }
    }

    private final class Slots: @unchecked Sendable {
        private let lock = Lock()
        private var free: Int

        init(count: Int) { free = count }

        /// As many as are free, up to `wanted`.
        func take(_ wanted: Int) -> Int {
            lock.withLock {
                let count = max(0, min(wanted, free))
                free -= count
                return count
            }
        }

        func give(_ count: Int) { lock.withLock { free += count } }
    }

    private final class Counter: @unchecked Sendable {
        private let lock = Lock()
        private var value = 0

        func take() -> Int {
            lock.withLock {
                defer { value += 1 }
                return value
            }
        }
    }
}
