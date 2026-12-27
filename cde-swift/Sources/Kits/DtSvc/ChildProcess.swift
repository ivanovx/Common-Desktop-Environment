import Foundation

/// Waits for the commands of actions.
enum ChildProcess {
    /// Exit code of a wait status; 128 + signal when it was killed.
    static func exitCode(_ status: Int32) -> Int32 {
        status & 0x7f == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)
    }

    static func wait(_ pid: pid_t) -> Int32 {
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0, errno == EINTR {}
        return exitCode(status)
    }

    /// Runs `body` with the exit code, on a small thread of its own.
    static func onExit(of pid: pid_t, _ body: @escaping @Sendable (Int32) -> Void) {
        let waiter = Thread { body(wait(pid)) }
        waiter.stackSize = 256 << 10
        waiter.start()
    }
}
