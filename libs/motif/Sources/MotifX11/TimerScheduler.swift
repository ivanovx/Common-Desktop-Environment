import Foundation

/// One-shot and repeating timers owned by the X thread.
///
/// The event loop sleeps in poll() until `nextDeadline`, so timers cost no
/// wakeups while nothing is due. Timers are keyed: scheduling a key that is
/// already pending replaces it, which gives cheap coalescing ("run once,
/// soon") for work such as throttled resize or batched session saves.
public final class TimerScheduler {
    public init() {}
    private struct Entry {
        var deadline: Date
        let interval: TimeInterval?
        let action: () -> Void
    }

    private var entries: [String: Entry] = [:]

    public var nextDeadline: Date? { entries.values.map(\.deadline).min() }

    public func schedule(_ key: String, after delay: TimeInterval, repeating: Bool = false,
                  _ action: @escaping () -> Void) {
        entries[key] = Entry(
            deadline: Date().addingTimeInterval(max(0, delay)),
            interval: repeating ? max(0.001, delay) : nil,
            action: action
        )
    }

    /// Schedules `key` only when it is not already pending.
    public func scheduleIfIdle(_ key: String, after delay: TimeInterval, _ action: @escaping () -> Void) {
        guard entries[key] == nil else { return }
        schedule(key, after: delay, action)
    }

    public func cancel(_ key: String) {
        entries.removeValue(forKey: key)
    }

    public func isScheduled(_ key: String) -> Bool { entries[key] != nil }

    /// Runs every due timer. Actions may schedule or cancel timers.
    public func fireDue(now: Date = Date()) {
        let due = entries.filter { $0.value.deadline <= now }.sorted { $0.value.deadline < $1.value.deadline }
        for (key, entry) in due {
            // A previous action in this pass may have cancelled or replaced it.
            guard let current = entries[key], current.deadline == entry.deadline else { continue }
            if let interval = entry.interval {
                var next = current
                next.deadline = max(now, entry.deadline).addingTimeInterval(interval)
                entries[key] = next
            } else {
                entries.removeValue(forKey: key)
            }
            entry.action()
        }
    }
}
