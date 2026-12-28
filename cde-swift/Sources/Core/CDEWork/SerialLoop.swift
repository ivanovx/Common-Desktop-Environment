import Dispatch
#if canImport(Glibc)
import Glibc
#endif

/// Work in order, one piece at a time: closures, timers and descriptors
/// that have something to read.
///
/// It has a thread only while there is something to do or to wait for, and
/// that thread sleeps in poll() until then. `init(forThisThread:)` and `run`
/// use the calling thread instead, for programs that do nothing else.
public final class SerialLoop: @unchecked Sendable {
    /// Names a timer or a watched descriptor for `cancel`.
    public struct Token: Hashable, Sendable {
        fileprivate let number: Int
    }

    private struct Timer {
        let deadline: UInt64
        let work: () -> Void
    }

    private struct Reader {
        let descriptor: Int32
        let handler: () -> Void
    }

    private let lock = Lock()
    private var jobs: [() -> Void] = []
    private var timers: [Token: Timer] = [:]
    private var readers: [Token: Reader] = [:]
    private var lastToken = 0
    /// A thread runs the loop, or `run` does.
    private var isRunning = false
    private var owner: pthread_t?
    /// For `run`: it stays when there is nothing to do.
    private let isPermanent: Bool
    /// The thread sleeps or is about to: a byte in the pipe wakes it.
    private var isWaiting = false
    private var pipeEnds: (read: Int32, write: Int32) = (-1, -1)

    public init() { isPermanent = false }

    /// A loop for `run`, which has to follow on this thread. Until then
    /// this thread counts as inside the loop, and the work waits.
    public init(forThisThread: Void) {
        isPermanent = true
        isRunning = true
        owner = pthread_self()
    }

    deinit {
        if pipeEnds.read >= 0 { close(pipeEnds.read) }
        if pipeEnds.write >= 0 { close(pipeEnds.write) }
    }

    // MARK: any thread

    /// Runs `work` after what was added before.
    public func async(_ work: @escaping () -> Void) {
        change { jobs.append(work) }
    }

    /// Runs `body` in its turn and returns its result; at once when the
    /// caller is already in this loop. The loop stands still meanwhile and
    /// `body` runs on the thread of the caller, which it never leaves.
    public func sync<T, E: Error>(_ body: () throws(E) -> T) throws(E) -> T {
        if isCurrent { return try body() }
        let turn = DispatchSemaphore(value: 0), end = DispatchSemaphore(value: 0)
        async {
            turn.signal()
            end.wait()
        }
        turn.wait()
        let thread = exchangeOwner(pthread_self())
        defer {
            _ = exchangeOwner(thread)
            end.signal()
        }
        return try body()
    }

    private func exchangeOwner(_ thread: pthread_t?) -> pthread_t? {
        lock.withLock {
            defer { owner = thread }
            return owner
        }
    }

    /// Runs `work` once, `seconds` from now.
    @discardableResult
    public func after(_ seconds: Double, _ work: @escaping () -> Void) -> Token {
        let deadline = MonotonicClock.now() &+ MonotonicClock.nanoseconds(seconds)
        return change {
            let token = nextToken()
            timers[token] = Timer(deadline: deadline, work: work)
            return token
        }
    }

    /// Runs `handler` whenever `descriptor` has something to read or is
    /// at its end, until it is cancelled.
    public func onRead(_ descriptor: Int32, _ handler: @escaping () -> Void) -> Token {
        change {
            let token = nextToken()
            readers[token] = Reader(descriptor: descriptor, handler: handler)
            return token
        }
    }

    /// Forgets a timer or a descriptor. Cancelled within the loop, it does
    /// not run any more; from elsewhere it can be running right now.
    public func cancel(_ token: Token) {
        change {
            timers[token] = nil
            readers[token] = nil
        }
    }

    /// The caller runs inside this loop.
    public var isCurrent: Bool {
        lock.withLock { owner.map { pthread_equal($0, pthread_self()) != 0 } ?? false }
    }

    /// Runs the loop on this thread for the rest of the program.
    public func run() -> Never {
        precondition(isPermanent && isCurrent, "not a loop for this thread")
        while true { turn() }
    }

    // MARK: the thread

    private func nextToken() -> Token {
        lastToken += 1
        return Token(number: lastToken)
    }

    /// Changes what there is to do, and sees to it that somebody does it.
    private func change<T>(_ body: () -> T) -> T {
        let (result, needsThread) = lock.withLock {
            let result = body()
            if isWaiting {
                isWaiting = false
                var byte: UInt8 = 1
                _ = write(pipeEnds.write, &byte, 1)
            }
            let needsThread = !isRunning && !isIdle
            if needsThread { isRunning = true }
            return (result, needsThread)
        }
        if needsThread { WorkerThread.start { [self] in runUntilIdle() } }
        return result
    }

    private var isIdle: Bool { jobs.isEmpty && timers.isEmpty && readers.isEmpty }

    private func runUntilIdle() {
        lock.withLock { owner = pthread_self() }
        while true {
            turn()
            let ends = lock.withLock {
                guard isIdle else { return false }
                (isRunning, owner) = (false, nil)
                return true
            }
            if ends { return }
        }
    }

    /// Runs what is due; sleeps first when nothing is.
    private func turn() {
        let work = lock.withLock {
            defer { jobs = [] }
            return jobs
        }
        for job in work { job() }

        let now = MonotonicClock.now()
        let due = lock.withLock { timers.filter { $0.value.deadline <= now }.sorted { $0.value.deadline < $1.value.deadline } }
        for (token, timer) in due {
            // One of the others may have cancelled it.
            guard lock.withLock({ timers.removeValue(forKey: token) }) != nil else { continue }
            timer.work()
        }
        wait()
    }

    private func wait() {
        var descriptors: [pollfd] = []
        var watched: [Token] = []
        var timeout: Int32 = -1
        let sleeps = lock.withLock {
            // The thread of the loop ends instead, except in `run`.
            if timers.isEmpty, readers.isEmpty, !isPermanent || !jobs.isEmpty { return false }
            openPipe()
            descriptors.append(pollfd(fd: pipeEnds.read, events: Int16(POLLIN), revents: 0))
            for (token, reader) in readers {
                watched.append(token)
                descriptors.append(pollfd(fd: reader.descriptor, events: Int16(POLLIN), revents: 0))
            }
            timeout = jobs.isEmpty ? self.timeout() : 0
            isWaiting = true
            return true
        }
        guard sleeps else { return }
        let ready = poll(&descriptors, nfds_t(descriptors.count), timeout)
        lock.withLock { isWaiting = false }
        guard ready > 0 else { return }
        if descriptors[0].revents != 0 { emptyPipe() }
        for (token, descriptor) in zip(watched, descriptors.dropFirst()) where descriptor.revents != 0 {
            guard let reader = lock.withLock({ readers[token] }) else { continue }
            if descriptor.revents & Int16(POLLNVAL) != 0 { cancel(token) } else { reader.handler() }
        }
    }

    /// Milliseconds for poll() until the next timer; -1 without one.
    private func timeout() -> Int32 {
        // Without the pipe nobody can wake the thread: it looks by itself.
        let longest: Int32 = pipeEnds.read < 0 ? 100 : 60_000
        guard let deadline = timers.values.map(\.deadline).min() else { return pipeEnds.read < 0 ? longest : -1 }
        let now = MonotonicClock.now()
        guard deadline > now else { return 0 }
        return Int32(min((deadline - now + 999_999) / 1_000_000, UInt64(longest)))
    }

    private func openPipe() {
        guard pipeEnds.read < 0 else { return }
        var ends: [Int32] = [-1, -1]
        guard pipe(&ends) == 0 else { return }
        for end in ends {
            _ = fcntl(end, F_SETFL, O_NONBLOCK)
            _ = fcntl(end, F_SETFD, FD_CLOEXEC)
        }
        pipeEnds = (ends[0], ends[1])
    }

    private func emptyPipe() {
        var bytes: (UInt64, UInt64) = (0, 0)
        while read(pipeEnds.read, &bytes, 16) > 0 {}
    }
}
