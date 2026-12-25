import Foundation

/// posix_spawn wrapper: children start with default signals and an empty
/// mask, whatever this process blocks.
public enum ChildProcess {
    public static func spawn(_ argv: [String], adding extra: [String: String] = [:],
                             searchPath: Bool = false, newGroup: Bool = false, passing fd: Int32? = nil) -> pid_t? {
        var environment = ProcessInfo.processInfo.environment
        environment.merge(extra) { $1 }
        var attributes = posix_spawnattr_t()
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var none = sigset_t(), all = sigset_t()
        sigemptyset(&none)
        sigfillset(&all)
        posix_spawnattr_setsigmask(&attributes, &none)
        posix_spawnattr_setsigdefault(&attributes, &all)
        var flags = Int32(POSIX_SPAWN_SETSIGMASK) | Int32(POSIX_SPAWN_SETSIGDEF)
        if newGroup { flags |= Int32(POSIX_SPAWN_SETPGROUP) }
        posix_spawnattr_setflags(&attributes, Int16(flags))
        descriptorLock.lock()
        defer { descriptorLock.unlock() }
        if let fd { _ = fcntl(fd, F_SETFD, 0) }
        defer { if let fd { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) } }

        let cArgs: [UnsafeMutablePointer<CChar>?] = argv.map { strdup($0) } + [nil]
        let cEnv: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (cArgs + cEnv).forEach { free($0) } }
        var pid: pid_t = 0
        let status = searchPath ? posix_spawnp(&pid, argv[0], nil, &attributes, cArgs, cEnv)
            : posix_spawn(&pid, argv[0], nil, &attributes, cArgs, cEnv)
        return status == 0 ? pid : nil
    }

    /// Exit code of a wait status; 128 + signal when it was killed.
    public static func exitCode(_ status: Int32) -> Int32 {
        status & 0x7f == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)
    }

    public static func wait(_ pid: pid_t) -> Int32 {
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0, errno == EINTR {}
        return exitCode(status)
    }

    public static func onExit(of pid: pid_t, _ body: @escaping @Sendable (Int32) -> Void) {
        let waiter = Thread { body(wait(pid)) }
        waiter.stackSize = 256 << 10
        waiter.start()
    }
}
