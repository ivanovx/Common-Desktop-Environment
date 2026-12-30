import CDESystemPaths
import CDEWork
import Foundation

/// Keeps the screen locked from the request until the user has typed the
/// password: `dtlock` does it, and is started again whenever it fails.
final class ScreenLocker {
    private let start: (SessionProgram) throws -> Void
    private let lock = Lock()
    private var isLocked = false
    private var failures = 0

    /// `start` runs a program of the session; it throws when it cannot,
    /// and when the session ends.
    init(start: @escaping (SessionProgram) throws -> Void) { self.start = start }

    func lockScreen() {
        let isNew = lock.withLock {
            defer { isLocked = true }
            return !isLocked
        }
        if isNew { run() }
    }

    private func run() {
        do {
            try start(SessionProgram(name: "screen lock", command: [companionPath(ScreenLock.program)], ended: { [self] in ended($0) }))
        } catch SessionError.missingExecutable {
            release()
            tellUnavailable()
        } catch {
            release()
        }
    }

    private func ended(_ status: Int32) {
        switch ScreenLock(rawValue: status) {
        case .unlocked: release()
        case .unavailable:
            release()
            tellUnavailable()
        case nil:
            // Somebody else may be at the keyboard. At once, but not in
            // circles when it can never succeed.
            let count = lock.withLock {
                failures += 1
                return failures
            }
            fputs("dtsession-swift: the screen lock failed (\(status))\n", stderr)
            BackgroundWork.run(after: count < 3 ? 0 : 1) { [self] in run() }
        }
    }

    private func release() { lock.withLock { (isLocked, failures) = (false, 0) } }

    private func tellUnavailable() {
        fputs("dtsession-swift: the screen cannot be locked\n", stderr)
        try? start(SessionProgram(name: "message", command: [
            companionPath("dterror"), "The screen cannot be locked: this system cannot check your password.", "Lock",
        ]))
    }
}
