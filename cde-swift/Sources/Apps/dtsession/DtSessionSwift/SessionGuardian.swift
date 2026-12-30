import CDESystemPaths
import CReaper
import Foundation
import enum DtSvcCore.ShortCommand
#if canImport(Glibc)
import Glibc
#endif

/// The session manager, for the signal handler: a plain global.
nonisolated(unsafe) private var managerProcess: pid_t = 0

/// The parent of the session manager. It inherits every program of the
/// session whose own parent has ended, so when the session is over it can
/// end what is left: programs without a window do not notice that the X
/// server went away.
enum SessionGuardian {
    /// How long programs have to end by themselves, then to be gone.
    private static let grace = 3.0, limit = 2.0

    /// Returns in a new process, the session manager; this one stays
    /// behind and ends after the session. Call before there are threads.
    /// Where the system has no reapers it only returns.
    static func start() {
        guard cde_become_reaper() == 0 else { return }
        let process = fork()
        if process == 0 { return cde_signal_when_parent_ends(SIGTERM) }
        guard process > 0 else { return }
        managerProcess = process
        for number in [SIGTERM, SIGINT, SIGHUP] { signal(number) { _ = kill(managerProcess, $0) } }

        let code = waitForManager()
        endPrograms()
        if let power = MachinePower(sessionExitCode: code),
           ProcessInfo.processInfo.environment[MachinePower.loginVariable] == nil {
            let command = power.command
            if ShortCommand.run(command[0], Array(command.dropFirst()))?.status != 0 {
                fputs("dtsession-swift: \(command.joined(separator: " ")) failed\n", stderr)
            }
        }
        exit(code)
    }

    private static func waitForManager() -> Int32 {
        while true {
            var status: Int32 = 0
            let ended = waitpid(-1, &status, 0)
            if ended == managerProcess { return ShortCommand.exitStatus(status) }
            if ended < 0, errno != EINTR { return 1 }
        }
    }

    private static func endPrograms() {
        send(SIGTERM)
        send(SIGCONT) // Also those that are stopped.
        if waitForAll(grace) { return }
        // Again and again: one may have started another meanwhile.
        let end = Date().addingTimeInterval(limit)
        repeat { send(SIGKILL) } while !waitForAll(0.1) && Date() < end
    }

    /// True when there are no more: orphans come here, so with the last
    /// child the last descendant is gone.
    private static func waitForAll(_ seconds: Double) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while true {
            let ended = waitpid(-1, nil, WNOHANG)
            if ended < 0, errno == ECHILD { return true }
            if ended > 0 { continue }
            guard Date() < end else { return false }
            usleep(20_000)
        }
    }

    private static func send(_ number: Int32) {
        guard cde_signal_descendants(number) != 0 else { return }
        for process in descendants(of: getpid(), parents: parents()) { _ = kill(process, number) }
    }

    /// The parent of each process, from /proc.
    private static func parents() -> [pid_t: pid_t] {
        var result: [pid_t: pid_t] = [:]
        for name in (try? FileManager.default.contentsOfDirectory(atPath: "/proc")) ?? [] {
            guard let process = pid_t(name), let stat = try? String(contentsOfFile: "/proc/\(name)/stat", encoding: .isoLatin1),
                  let parent = parent(stat: stat) else { continue }
            result[process] = parent
        }
        return result
    }

    /// "12 (name) S 7 ...": the name may have spaces and brackets in it.
    static func parent(stat: String) -> pid_t? {
        guard let end = stat.lastIndex(of: ")") else { return nil }
        let fields = stat[stat.index(after: end)...].split(separator: " ")
        return fields.count > 1 ? pid_t(fields[1]) : nil
    }

    static func descendants(of process: pid_t, parents: [pid_t: pid_t]) -> [pid_t] {
        let children = Dictionary(grouping: parents.keys) { parents[$0]! }
        var result: [pid_t] = [], next = children[process] ?? []
        while let process = next.popLast() {
            result.append(process)
            next += children[process] ?? []
        }
        return result
    }
}
