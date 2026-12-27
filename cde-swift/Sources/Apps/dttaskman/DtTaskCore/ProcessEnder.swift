import DtSvcCore
import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum EndRequest: Sendable {
    /// Asks the process to end; it can save its work.
    case end
    /// The kernel removes it at once.
    case force

    var signal: Int32 { self == .end ? SIGTERM : SIGKILL }
    var signalName: String { self == .end ? "TERM" : "KILL" }
}

public enum EndResult: Equatable, Sendable {
    case sent
    /// It ended by itself before that.
    case gone
    case wrongPassword
    /// sudo knows the password but does not let this user be root.
    case notAllowed
    case failed(String)
}

/// Ends processes. Those of root only with a password, which sudo or su
/// check: this program has no rights of its own and keeps no password.
public enum ProcessEnder {
    public enum Method: Equatable, Sendable {
        /// This program runs as root itself.
        case direct
        /// sudo takes the password that the user types in the window.
        case sudo(String)
        /// su asks for the password of root in a terminal.
        case terminal(String)
        case none
    }

    /// Not from PATH: the password goes to this program.
    private static let places = ["/usr/bin/", "/usr/local/bin/", "/bin/", "/run/wrappers/bin/"]

    static func find(_ name: String) -> String? { places.map { $0 + name }.first { access($0, X_OK) == 0 } }

    /// Asks for the password of root, in a terminal.
    public static var su: String? { find("su") }

    /// How a process of root can be ended here. It runs sudo, so not on the
    /// X thread.
    public static func rootMethod() -> Method {
        if geteuid() == 0 { return .direct }
        // Where sudo wants no password su asks for one: without a password
        // nothing of root is ended.
        if let sudo = find("sudo"), let check = run(sudo, ["-k", "-n", "true"]), check.status != 0 { return .sudo(sudo) }
        return su.map { .terminal($0) } ?? .none
    }

    /// Ends a process of this user.
    public static func end(_ entry: ProcessEntry, _ request: EndRequest) -> EndResult {
        guard entry.canEnd else { return .failed("This process cannot be ended.") }
        guard !entry.needsPassword || geteuid() == 0 else { return .failed("A password is needed to end this process.") }
        guard TaskSampler.isRunning(entry.identity) else { return .gone }
        if kill(entry.pid, request.signal) == 0 { return .sent }
        return errno == ESRCH ? .gone : .failed(String(cString: strerror(errno)))
    }

    /// Ends a process of root. It waits for sudo, so not on the X thread.
    public static func end(_ entry: ProcessEntry, _ request: EndRequest, sudo: String, password: String) -> EndResult {
        guard entry.canEnd else { return .failed("This process cannot be ended.") }
        guard !password.isEmpty, !password.contains(where: \.isNewline) else { return .wrongPassword }
        // The process may have ended while the password was typed.
        guard TaskSampler.isRunning(entry.identity) else { return .gone }
        guard let kill = find("kill") else { return .failed("The program kill is not installed.") }
        // -k: also when sudo still remembers an earlier password.
        guard let result = run(sudo, ["-k", "-S", "-p", "", "--", kill, "-" + request.signalName, String(entry.pid)],
                               input: Data((password + "\n").utf8)) else { return .failed("sudo cannot be started.") }
        return self.result(status: result.status, output: result.text)
    }

    static func result(status: Int32?, output: String) -> EndResult {
        if status == 0 { return .sent }
        let text = output.lowercased()
        if text.contains("no such process") { return .gone }
        if text.contains("incorrect password") || text.contains("incorrect authentication") { return .wrongPassword }
        if text.contains("not in the sudoers") || text.contains("not allowed to") || text.contains("may not run sudo") {
            return .notAllowed
        }
        let line = output.split(whereSeparator: \.isNewline).last.map(String.init)
        return .failed(line ?? "sudo ended with status \(status ?? -1).")
    }

    /// The command for a terminal in which su asks for the password of root.
    public static func terminalCommand(_ entry: ProcessEntry, _ request: EndRequest, su: String) -> [String] {
        let command = "kill -\(request.signalName) \(entry.pid)"
        return ["/bin/sh", "-c", "echo 'The password of root is needed: \(command)'; \(su) root -c '\(command)' "
            + "|| { echo 'Not done. Press Return.'; read answer; }"]
    }

    private static func run(_ program: String, _ arguments: [String], input: Data? = nil) -> ShortCommand.Result? {
        // Its answers are read, so they must be in English.
        let environment = ProcessInfo.processInfo.environment.merging(["LC_ALL": "C", "LANGUAGE": "C"]) { $1 }
        return ShortCommand.run(program, arguments, input: input, capture: true, mergeErrors: true, environment: environment)
    }
}
