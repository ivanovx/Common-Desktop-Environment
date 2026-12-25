import DtPanelCore
import Foundation

/// Състояние, което се обновява от асинхронните колектори и се чете от X11 цикъла.
/// Колекторите работят в други нишки; Xlib се вика само от главната нишка.
final class PanelState: @unchecked Sendable {
    struct Snapshot {
        var now: Date
        var monitors: [String: FileStatus]
        var stats: SystemStats
    }

    private let lock = NSLock()
    private var now = Date()
    private var monitors: [String: FileStatus] = [:]
    private var stats = SystemStats()
    private var dirty = true
    /// Wakes the X loop; set once, before the collectors start.
    var onDirty: () -> Void = {}

    func setNow(_ d: Date) { update { now = d; return true } }
    func setMonitor(_ key: String, _ s: FileStatus) {
        // The monitors report every few seconds; repaint only on a change.
        update {
            let changed = monitors[key]?.hasContent != s.hasContent
            monitors[key] = s
            return changed
        }
    }
    func setStats(_ s: SystemStats) { update { stats = s; return true } }

    private func update(_ change: () -> Bool) {
        lock.lock()
        let changed = change()
        if changed { dirty = true }
        lock.unlock()
        if changed { onDirty() }
    }

    func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        return Snapshot(now: now, monitors: monitors, stats: stats)
    }

    /// Връща true (и нулира флага), ако има нови данни за изобразяване.
    func takeDirty() -> Bool {
        lock.lock(); defer { lock.unlock() }
        let d = dirty
        dirty = false
        return d
    }
}
