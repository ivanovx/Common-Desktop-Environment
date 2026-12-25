// Starting the command of an action (DtSvc CmdInv.c, CmdMain.c, and dtexec,
// which held terminals open and sent errors to the log).

import DtSvcCore
import Foundation

public struct CommandLauncher: Sendable {
    public var environment: Environment
    /// Terminal emulators to look for (`localTerminal` in C). They must
    /// understand -title and -e.
    public var terminals = ["dtterm", "xterm"]
    /// Seconds that a TERMINAL stays at least, so that an error can be read.
    public var minimumTerminalTime = 3

    public init(environment: Environment) { self.environment = environment }

    /// What will be run: the command itself, or a terminal with it inside.
    public func commandLine(for plan: CommandPlan) throws -> [String] {
        if let host = plan.hosts.first, !plan.hosts.contains(where: HostNames.isLocal) {
            throw ActionError.remoteHost(action: plan.title, host: host)
        }
        guard let program = plan.arguments.first, let command = find(program, directory: plan.directory) else {
            throw ActionError.cannotExecute(plan.arguments.first ?? plan.title)
        }
        let words = [command] + plan.arguments.dropFirst()
        guard plan.window != .noStdio else { return words }
        guard let terminal = terminals.lazy.compactMap({ find($0, directory: nil) }).first else {
            throw ActionError.terminalMissing(terminals.first ?? "")
        }
        return [terminal, "-title", plan.title] + plan.terminalOptions
            + ["-e", "/bin/sh", "-c", script(for: plan.window), "sh"] + words
    }

    private func find(_ program: String, directory: String?) -> String? {
        findExecutable(program, path: environment["PATH"], directory: directory)
            ?? (program.contains("/") ? nil : findExecutable(CDEPaths.installation(environment) + "/bin/" + program, path: nil))
    }

    /// Runs the words after it and keeps the terminal. An interrupt is for
    /// the command only.
    private func script(for window: WindowType) -> String {
        let run = "trap : INT QUIT; "
        if window == .permanentTerminal {
            // Closing the window ends it.
            return run + #""$@"; while :; do sleep 86400; done"#
        }
        return run + #"b=$(date +%s); "$@"; s=$?; t=$((\#(minimumTerminalTime) - $(date +%s) + b)); "#
            + #"[ $t -gt 0 ] && sleep $t; exit $s"#
    }

    /// Starts the command in its directory. Its errors go to the error log.
    public func launch(_ plan: CommandPlan, log: MessageLog = .shared) throws -> pid_t {
        let words = try commandLine(for: plan)
        var environment = environment
        environment["PWD"] = plan.directory
        return try Self.spawn(words, environment: environment, directory: plan.directory, log: log)
    }

    static func spawn(_ words: [String], environment: Environment, directory: String, log: MessageLog) throws -> pid_t {
        #if os(Linux)
        var actions = posix_spawn_file_actions_t(), attributes = posix_spawnattr_t()
        #else
        var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?   // pointers on the BSDs
        #endif
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attributes)
        }
        posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        let errors = log.open()
        defer { if let errors { close(errors) } }
        if let errors { posix_spawn_file_actions_adddup2(&actions, errors, STDERR_FILENO) }
        if isatty(STDOUT_FILENO) == 0, let errors, fcntl(STDOUT_FILENO, F_GETFD) < 0 {
            // Without a standard output the first file opened would become it.
            posix_spawn_file_actions_adddup2(&actions, errors, STDOUT_FILENO)
        }
        posix_spawn_file_actions_addchdir_np(&actions, directory)

        var none = sigset_t(), all = sigset_t()
        sigemptyset(&none)
        sigfillset(&all)
        posix_spawnattr_setsigmask(&attributes, &none)
        posix_spawnattr_setsigdefault(&attributes, &all)
        let flags = Int32(POSIX_SPAWN_SETSIGMASK) | Int32(POSIX_SPAWN_SETSIGDEF) | Int32(POSIX_SPAWN_SETPGROUP)
        posix_spawnattr_setflags(&attributes, Int16(flags))

        let arguments: [UnsafeMutablePointer<CChar>?] = words.map { strdup($0) } + [nil]
        let variables: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (arguments + variables).forEach { free($0) } }
        var pid: pid_t = 0
        let status = posix_spawn(&pid, words[0], &actions, &attributes, arguments, variables)
        guard status == 0 else {
            throw status == ENOENT || status == EACCES || status == ENOEXEC
                ? ActionError.cannotExecute(words[0])
                : ActionError.message("\"\(words[0])\" could not be started: \(String(cString: strerror(status)))")
        }
        return pid
    }
}
