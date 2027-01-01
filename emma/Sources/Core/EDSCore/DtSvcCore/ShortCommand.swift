// Short commands a program runs and waits for (dbus-daemon --fork, xrdb,
// sh -c, lpstat, the applets' commands, mail).
//
// Foundation's Process is not used for them: on FreeBSD it may never see
// the exit of a child that is already a zombie when it starts to watch it
// (dbus-daemon --fork exits at once), and waitUntilExit() then spins in
// the run loop for ever. posix_spawn and waitpid have no such race.

import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum ShortCommand {
    public struct Result: Sendable {
        /// The exit status (128 + signal when killed); nil when the child
        /// was reaped elsewhere.
        public var status: Int32?
        public var output: Data

        public var text: String { String(decoding: output, as: UTF8.self) }
    }

    /// Runs `path` with `arguments` and waits for it.
    ///  - input: written to its standard input (else /dev/null).
    ///  - capture: its standard output is read and returned.
    ///  - quietOutput: its standard output goes to /dev/null (without capture).
    ///  - quietErrors: its standard error goes to /dev/null.
    ///  - mergeErrors: its standard error goes where its output goes.
    ///  - environment: the whole environment; nil keeps this process's.
    /// Nil when it could not be started. Input and capture are not used
    /// together: the input is written whole before the output is read.
    public static func run(_ path: String, _ arguments: [String], input: Data? = nil,
                           capture: Bool = false, quietOutput: Bool = false,
                           quietErrors: Bool = false, mergeErrors: Bool = false,
                           environment: [String: String]? = nil) -> Result? {
        var inPipe: [Int32] = [-1, -1], outPipe: [Int32] = [-1, -1]
        if input != nil {
            guard pipe(&inPipe) == 0 else { return nil }
        }
        if capture {
            guard pipe(&outPipe) == 0 else {
                if input != nil { close(inPipe[0]); close(inPipe[1]) }
                return nil
            }
        }
        // The child gets them only through dup2, which clears the flag.
        for fd in inPipe + outPipe where fd >= 0 { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }

        // Writing to a command that has gone must not kill the caller. Left
        // ignored: restoring it would race with other threads that write.
        if input != nil { _ = signal(SIGPIPE, SIG_IGN) }

        let pid = spawn(path, arguments, environment: environment) { actions in
            if input != nil {
                posix_spawn_file_actions_adddup2(actions, inPipe[0], STDIN_FILENO)
            } else {
                posix_spawn_file_actions_addopen(actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
            }
            if capture {
                posix_spawn_file_actions_adddup2(actions, outPipe[1], STDOUT_FILENO)
            } else if quietOutput {
                posix_spawn_file_actions_addopen(actions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0)
            }
            if mergeErrors {
                posix_spawn_file_actions_adddup2(actions, STDOUT_FILENO, STDERR_FILENO)
            } else if quietErrors {
                posix_spawn_file_actions_addopen(actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
            }
        }
        if input != nil { close(inPipe[0]) }
        if capture { close(outPipe[1]) }
        guard let pid else {
            if input != nil { close(inPipe[1]) }
            if capture { close(outPipe[0]) }
            return nil
        }

        if let input {
            input.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
                var offset = 0
                while offset < buffer.count {
                    let written = write(inPipe[1], buffer.baseAddress! + offset, buffer.count - offset)
                    if written > 0 { offset += written } else if written < 0 && errno == EINTR { continue } else { break }
                }
            }
            close(inPipe[1])
        }
        var output = Data()
        if capture {
            var chunk = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = read(outPipe[0], &chunk, chunk.count)
                if count > 0 { output.append(contentsOf: chunk[0..<count]) } else if count < 0 && errno == EINTR { continue } else { break }
            }
            close(outPipe[0])
        }

        return Result(status: wait(for: pid), output: output)
    }

    /// Waits for a child: its exit status, 128 + signal when killed; nil
    /// when it was reaped elsewhere.
    public static func wait(for pid: pid_t) -> Int32? {
        var status: Int32 = 0
        while waitpid(pid, &status, 0) != pid {
            if errno != EINTR { return nil }
        }
        return exitStatus(status)
    }

    /// The status that waitpid gives, as a shell shows it: 128 + signal
    /// for a program that was killed.
    public static func exitStatus(_ status: Int32) -> Int32 {
        // WIFEXITED / WEXITSTATUS, which Swift does not import.
        status & 0x7f == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)
    }

    #if os(Linux)
    public typealias FileActions = posix_spawn_file_actions_t
    #else
    public typealias FileActions = posix_spawn_file_actions_t?   // a pointer on the BSDs
    #endif

    /// Starts `path`; the caller waits for it. `ownGroup`: signals to the
    /// process group of the caller do not reach it.
    public static func spawn(_ path: String, _ arguments: [String], environment: [String: String]? = nil, ownGroup: Bool = false,
                             files: (UnsafeMutablePointer<FileActions>) -> Void = { _ in }) -> pid_t? {
        #if os(Linux)
        var actions = posix_spawn_file_actions_t(), attributes = posix_spawnattr_t()
        #else
        var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
        #endif
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attributes)
        }
        files(&actions)

        // The caller may ignore or block signals; the child must not.
        var none = sigset_t(), all = sigset_t()
        sigemptyset(&none)
        sigfillset(&all)
        posix_spawnattr_setsigmask(&attributes, &none)
        posix_spawnattr_setsigdefault(&attributes, &all)
        var flags = Int32(POSIX_SPAWN_SETSIGMASK) | Int32(POSIX_SPAWN_SETSIGDEF)
        if ownGroup {
            posix_spawnattr_setpgroup(&attributes, 0)
            flags |= Int32(POSIX_SPAWN_SETPGROUP)
        }
        posix_spawnattr_setflags(&attributes, Int16(flags))

        let words = [path] + arguments
        let argv: [UnsafeMutablePointer<CChar>?] = words.map { strdup($0) } + [nil]
        let envp: [UnsafeMutablePointer<CChar>?] =
            (environment ?? ProcessInfo.processInfo.environment).map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (argv + envp).forEach { free($0) } }
        var pid: pid_t = 0
        return posix_spawn(&pid, path, &actions, &attributes, argv, envp) == 0 ? pid : nil
    }

    /// The first executable `name` in PATH (or `name` itself when it has a
    /// slash), as /usr/bin/env would find it.
    public static func find(_ name: String, environment: [String: String]? = nil) -> String? {
        if name.contains("/") { return access(name, X_OK) == 0 ? name : nil }
        let path = (environment ?? ProcessInfo.processInfo.environment)["PATH"] ?? "/usr/local/bin:/usr/bin:/bin"
        for directory in path.split(separator: ":") where !directory.isEmpty {
            let candidate = "\(directory)/\(name)"
            var isDirectory = ObjCBool(false)
            if FileManager.default.fileExists(atPath: candidate, isDirectory: &isDirectory), !isDirectory.boolValue,
               access(candidate, X_OK) == 0 { return candidate }
        }
        return nil
    }
}
