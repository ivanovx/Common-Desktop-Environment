import CDEFreedesktop
import Dispatch
import Foundation
import enum DtSvcCore.ShortCommand
#if canImport(Glibc)
import Glibc
#endif

extension SessionSupervisor {
    func readyCount(locked: Bool) -> Int {
        readyCondition.lock()
        defer { readyCondition.unlock() }
        return readyCount
    }

    /// Waits until a _DT_WM_READY newer than `count` arrives, the WM exits,
    /// or `timeout` seconds pass.
    func waitForWindowManagerReady(after count: Int, process: Process, timeout: Int) -> Bool {
        let deadline = Date().addingTimeInterval(TimeInterval(timeout))
        readyCondition.lock()
        defer { readyCondition.unlock() }
        while readyCount <= count {
            if !process.isRunning { return false }
            let next = min(deadline, Date().addingTimeInterval(0.25))
            if !readyCondition.wait(until: next) && Date() >= deadline { return readyCount > count }
        }
        return true
    }

    /// A WM exit must not be interpreted as the user's request to log out.
    /// Try a small, bounded number of restarts so dtsession does not create an
    /// endless crash loop. Explicit logout is identified by isFinishing.
    func restartWindowManager(after status: Int32) -> Bool {
        exitLock.lock()
        guard !isStopping, !isFinishing,
              windowManagerRestartAttempts < 2,
              let command = windowManagerCommand else {
            exitLock.unlock()
            return false
        }
        windowManagerRestartAttempts += 1
        let attempt = windowManagerRestartAttempts
        exitLock.unlock()

        fputs("dtsession-swift: window manager exited with status \(status); restart attempt \(attempt)/2\n", stderr)
        do {
            let before = readyCount(locked: true)
            let replacement = try launch(name: "window manager", command: command)
            if sessionWindow != nil {
                if !waitForWindowManagerReady(after: before, process: replacement,
                                              timeout: windowManagerReadyTimeout) {
                    fputs("dtsession-swift: restarted window manager did not report readiness\n", stderr)
                    if replacement.isRunning { replacement.terminate() }
                }
            }
            return true
        } catch {
            fputs("dtsession-swift: could not restart window manager: \(error)\n", stderr)
            return false
        }
    }
}
