#if canImport(Glibc)
import Glibc
#endif

/// Nanoseconds of CLOCK_MONOTONIC: unaffected by changes of the wall clock,
/// and read without Foundation or any allocation.
public enum MonotonicClock {
    @inline(__always)
    public static func now() -> UInt64 {
        var time = timespec()
        clock_gettime(CLOCK_MONOTONIC, &time)
        return UInt64(time.tv_sec) &* 1_000_000_000 &+ UInt64(time.tv_nsec)
    }

    @inline(__always)
    public static func nanoseconds(_ seconds: Double) -> UInt64 {
        seconds <= 0 ? 0 : UInt64((seconds * 1_000_000_000).rounded())
    }
}

/// One-shot and repeating timers owned by the X thread.
///
/// The event loop sleeps in poll() until `nextDeadline`, so timers cost no
/// wakeups while nothing is due (the poll timeout does what timerfd or
/// EVFILT_TIMER would, with one descriptor less). Timers are keyed:
/// scheduling a key that is already pending replaces it, which gives cheap
/// coalescing ("run once, soon") for work such as throttled resize or
/// batched session saves.
public final class TimerScheduler {
    public init() {}

    private struct Entry {
        var deadline: UInt64
        let interval: UInt64?
        let action: () -> Void
    }

    private var entries: [String: Entry] = [:]

    /// Monotonic time (MonotonicClock) of the earliest pending timer.
    public var nextDeadline: UInt64? {
        var earliest: UInt64?
        for entry in entries.values where earliest.map({ entry.deadline < $0 }) ?? true { earliest = entry.deadline }
        return earliest
    }

    /// Milliseconds until the next timer, for poll(); -1 waits forever.
    public func pollTimeout(now: UInt64 = MonotonicClock.now(), cap: Int32 = 60_000) -> Int32 {
        guard let deadline = nextDeadline else { return -1 }
        guard deadline > now else { return 0 }
        let milliseconds = (deadline - now + 999_999) / 1_000_000
        return Int32(min(milliseconds, UInt64(cap)))
    }

    /// `delay` and repeat interval in seconds.
    public func schedule(_ key: String, after delay: Double, repeating: Bool = false,
                         _ action: @escaping () -> Void) {
        let delay = MonotonicClock.nanoseconds(delay)
        entries[key] = Entry(
            deadline: MonotonicClock.now() &+ delay,
            interval: repeating ? max(1_000_000, delay) : nil,
            action: action
        )
    }

    /// Schedules `key` only when it is not already pending.
    public func scheduleIfIdle(_ key: String, after delay: Double, _ action: @escaping () -> Void) {
        guard entries[key] == nil else { return }
        schedule(key, after: delay, action)
    }

    public func cancel(_ key: String) {
        entries.removeValue(forKey: key)
    }

    public func isScheduled(_ key: String) -> Bool { entries[key] != nil }

    /// Runs every due timer, earliest first. Actions may schedule or cancel timers.
    public func fireDue(now: UInt64 = MonotonicClock.now()) {
        var due: [(key: String, deadline: UInt64)] = []
        for (key, entry) in entries where entry.deadline <= now { due.append((key, entry.deadline)) }
        guard !due.isEmpty else { return }
        due.sort { $0.deadline < $1.deadline }
        for (key, deadline) in due {
            // A previous action in this pass may have cancelled or replaced it.
            guard var current = entries[key], current.deadline == deadline else { continue }
            if let interval = current.interval {
                current.deadline = max(now, deadline) &+ interval
                entries[key] = current
            } else {
                entries.removeValue(forKey: key)
            }
            current.action()
        }
    }
}
