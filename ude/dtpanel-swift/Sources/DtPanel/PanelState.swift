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

    func setNow(_ d: Date) { lock.lock(); now = d; dirty = true; lock.unlock() }
    func setMonitor(_ key: String, _ s: FileStatus) { lock.lock(); monitors[key] = s; dirty = true; lock.unlock() }
    func setStats(_ s: SystemStats) { lock.lock(); stats = s; dirty = true; lock.unlock() }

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
