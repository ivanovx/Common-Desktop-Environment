import CX11
import DtwmCore
import Foundation
import MotifX11
#if canImport(Glibc)
import Glibc
#endif

// The loop of the X thread and what happens between two batches of events.
extension WindowManager {
    func run() {
        scheduleClock()
        let sources = [sessionSource, frontPanel == nil ? nil : applications.source].compactMap { $0 }
        X11EventLoop(
            display: display, sources: sources, scheduler: scheduler, mailbox: mailbox,
            dispatch: { [unowned self] event in process(&event) }
        )
        .run(while: { !self.shouldQuit }, onBatchEnd: { self.commitBatch() })
        shutdown()
    }

    /// The messages of the X session manager, while there is one.
    private var sessionSource: X11EventLoop.Source? {
        guard let descriptor = sessionInterop?.fileDescriptor else { return nil }
        return X11EventLoop.Source(fileDescriptor: descriptor) { [weak self] in
            guard let self, let interop = sessionInterop else { return false }
            guard interop.processMessages() else {
                interop.close()
                sessionInterop = nil
                return false
            }
            return true
        }
    }

    /// The panel clock shows minutes: wake once at the start of each minute
    /// instead of every second.
    /// With seconds shown it wakes every second, still on the second.
    func scheduleClock() {
        var now = timespec()
        clock_gettime(CLOCK_REALTIME, &now)
        let fraction = Double(now.tv_nsec) / 1_000_000_000
        let seconds = appletTray?.clock.showsSeconds ?? false
        let delay = seconds ? 1 - fraction : 60 - Double(now.tv_sec % 60) - fraction
        scheduler.schedule("clock", after: delay + 0.05) { [unowned self] in
            frontPanel?.tick()
            scheduleClock()
        }
    }

    /// Timeouts and the throttled session save are checked once a second,
    /// but only while one of them is pending: an idle WM has no timer but
    /// the clock.
    private func scheduleHousekeepingIfNeeded() {
        guard sessionSavePending || !pendingCloseDeadlines.isEmpty else { return }
        scheduler.scheduleIfIdle("housekeeping", after: 1) { [unowned self] in
            expireSaveYourselfCloses()
            if sessionSavePending { saveSessionInBackground() }
            scheduleHousekeepingIfNeeded()
        }
    }

    /// End of an event batch: everything invalidated while handling the
    /// batch is painted and published once, then the connection is flushed
    /// with a single write.
    private func commitBatch() {
        scheduleHousekeepingIfNeeded()
        if let pending = pendingPointerFocus {
            if !scheduler.isScheduled("pointer-focus") {
                scheduler.schedule("pointer-focus", after: pending.deadline.timeIntervalSinceNow) { [unowned self] in
                    firePendingPointerFocusIfDue()
                }
            }
        } else {
            scheduler.cancel("pointer-focus")
        }
        commitDecorations()
        if stackingChanged { publishClientStackingList() }
        if frontPanelDirty {
            frontPanelDirty = false
            frontPanel?.update(
                workspaces: workspaces.names,
                current: workspaces.current,
                windows: frontPanelTasks()
            )
        }
        XFlush(display)
    }
}
