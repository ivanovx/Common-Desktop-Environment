import CDEFreedesktop
import Foundation
import enum DtSvcCore.ShortCommand
#if canImport(Glibc)
import Glibc
#endif

extension SessionSupervisor {
    /// _DT_WM_READY messages seen so far.
    var readyMessages: Int { readyCondition.withLock { readyCount } }

    /// Waits until a _DT_WM_READY newer than `count` arrives, the WM exits,
    /// or `timeout` seconds pass.
    func waitForWindowManagerReady(after count: Int, process: SessionChild, timeout: Int) -> Bool {
        let deadline = Date().addingTimeInterval(TimeInterval(timeout))
        return readyCondition.withLock {
            // The end of a program wakes this too.
            while readyCount <= count, process.isRunning, readyCondition.wait(until: deadline) {}
            return readyCount > count
        }
    }

    func windowManager(_ command: [String]) -> SessionProgram {
        SessionProgram(name: "window manager", command: command, endsSession: true)
    }

    /// A WM exit must not be interpreted as the user's request to log out.
    /// Try a small, bounded number of restarts so dtsession does not create an
    /// endless crash loop. Explicit logout is identified by isFinishing.
    func restartWindowManager(after status: Int32) -> Bool {
        let attempt = exitLock.withLock { () -> Int? in
            guard !isStopping, !isFinishing, windowManagerRestartAttempts < 2 else { return nil }
            windowManagerRestartAttempts += 1
            return windowManagerRestartAttempts
        }
        guard let attempt, let command = windowManagerCommand else { return false }

        fputs("dtsession-swift: window manager exited with status \(status); restart attempt \(attempt)/2\n", stderr)
        do {
            let before = readyMessages
            let replacement = try launch(windowManager(command))
            if sessionWindow != nil,
               !waitForWindowManagerReady(after: before, process: replacement, timeout: windowManagerReadyTimeout) {
                fputs("dtsession-swift: restarted window manager did not report readiness\n", stderr)
                replacement.send(SIGTERM)
            }
            return true
        } catch {
            fputs("dtsession-swift: could not restart window manager: \(error)\n", stderr)
            return false
        }
    }
}
