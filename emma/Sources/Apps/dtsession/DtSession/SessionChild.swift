import EDSWork
import Foundation
import enum DtSvcCore.ShortCommand
#if canImport(Glibc)
import Glibc
#endif

/// A program that the session manager started.
///
/// Not Foundation's Process: that sees the end of a program only when the
/// programs it left behind have ended too, and the session would wait for
/// a script that has started something in the background. Nor does each
/// program have a thread that waits for it: SIGCHLD tells of all of them.
final class SessionChild: @unchecked Sendable {
    /// When something else has taken the status of the program.
    static let unknownStatus: Int32 = -1

    let name: String
    let processIdentifier: pid_t
    private let onEnd: (SessionChild, Int32) -> Void
    private let condition = NSCondition()
    private var status: Int32?

    private static let lock = Lock()
    nonisolated(unsafe) private static var running: [SessionChild] = []

    /// `ended` runs once, on a thread of its own, with the exit status
    /// (128 + signal when killed). Nil when the program cannot be started.
    init?(name: String, path: String, arguments: [String], environment: [String: String], directory: String? = nil,
          ended: @escaping (SessionChild, Int32) -> Void = { _, _ in }) {
        SessionSignals.start
        // What this program has open is not for the others.
        for descriptor in Int32(3)..<256 { _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC) }
        // The shell changes the directory: not every system has that for posix_spawn.
        let process = directory.map {
            ShortCommand.spawn("/bin/sh", ["-c", "cd -- \"$0\"; exec \"$@\"", $0, path] + arguments,
                               environment: environment, ownGroup: true)
        } ?? ShortCommand.spawn(path, arguments, environment: environment, ownGroup: true)
        guard let process else { return nil }
        self.name = name
        processIdentifier = process
        onEnd = ended
        Self.lock.withLock { Self.running.append(self) }
        // It may have ended before it was in the list.
        Self.collect()
    }

    /// Takes the status of every program that has ended.
    static func collect() {
        let ended = lock.withLock {
            let ended = running.compactMap { child -> (SessionChild, Int32)? in
                var status: Int32 = 0
                let process = waitpid(child.processIdentifier, &status, WNOHANG)
                if process == child.processIdentifier { return (child, ShortCommand.exitStatus(status)) }
                return process < 0 && errno == ECHILD ? (child, unknownStatus) : nil
            }
            running.removeAll { child in ended.contains { $0.0 === child } }
            return ended
        }
        for (child, status) in ended { child.finish(status) }
    }

    private func finish(_ status: Int32) {
        condition.withLock {
            self.status = status
            condition.broadcast()
        }
        BackgroundWork.dedicated { [self] in onEnd(self, status) }
    }

    var isRunning: Bool { condition.withLock { status == nil } }

    func send(_ signal: Int32) {
        // Not to another program that has got the number since.
        Self.lock.withLock {
            if Self.running.contains(where: { $0 === self }) { _ = kill(processIdentifier, signal) }
        }
    }

    /// Waits for the end, but not longer than `seconds`.
    func wait(_ seconds: Double) {
        let deadline = Date().addingTimeInterval(seconds)
        condition.withLock {
            while status == nil, condition.wait(until: deadline) {}
        }
    }
}
