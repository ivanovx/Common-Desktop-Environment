// Пускане на програми от процеса за дисплея: execute() и runAndWait() от
// dtlogin/session.c.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Статус от waitpid().
public struct ProcessResult: Equatable, CustomStringConvertible {
    public let status: Int32
    public init(status: Int32) { self.status = status }

    /// Сигналът, убил процеса, или nil.
    public var signal: Int32? { status & 0x7F == 0 ? nil : status & 0x7F }
    /// Кодът на изход, или nil при сигнал.
    public var exitCode: Int32? { signal == nil ? (status >> 8) & 0xFF : nil }

    public var description: String {
        signal.map { "killed by signal \($0)" } ?? "exit code \(exitCode ?? 0)"
    }
}

/// От чие име да върви процесът.
public struct ProcessIdentity: Equatable {
    public var user: String
    public var uid: uid_t
    public var gid: gid_t
    public init(user: String, uid: uid_t, gid: gid_t) {
        self.user = user; self.uid = uid; self.gid = gid
    }
    public init(_ entry: PasswdEntry) { self.init(user: entry.name, uid: entry.uid, gid: entry.gid) }

    /// Сваля правата окончателно. Вика се само в дете. Без `withGroups` остават
    /// наследените групи.
    func assume(withGroups: Bool = true) -> Bool {
        (!withGroups || initgroups(user, gid) == 0) && setgid(gid) == 0 && setuid(uid) == 0
            && (uid == 0 || setuid(0) != 0)
    }
}

/// Замества процеса. Файл без "#!" се изпълнява от /bin/sh, както в C.
/// Връща се само при грешка.
func executeProgram(_ argv: [String], environment: ProcessEnvironment) {
    guard let program = argv.first else { errno = EINVAL; return }
    withCStrings(environment.entries) { env in
        withCStrings(argv) { _ = execve(program, $0, env) }
        if errno == ENOEXEC {
            withCStrings(["/bin/sh"] + argv) { _ = execve("/bin/sh", $0, env) }
        }
    }
}

/// Затваря всичко освен 0, 1 и 2.
func closeInheritedDescriptors() {
    for fd in 3..<Int32(max(256, min(sysconf(Int32(_SC_OPEN_MAX)), 4096))) { close(fd) }
}

public struct ProcessLauncher {
    public var argv: [String]
    public var environment: ProcessEnvironment
    public var identity: ProcessIdentity?
    /// Дескриптори за stdin и stdout; nil ги оставя наследени.
    public var input: Int32?
    public var output: Int32?

    public init(argv: [String], environment: ProcessEnvironment, identity: ProcessIdentity? = nil,
                input: Int32? = nil, output: Int32? = nil) {
        self.argv = argv; self.environment = environment; self.identity = identity
        self.input = input; self.output = output
    }

    /// Пуска програмата в нова група процеси. nil при неуспешен fork().
    public func start(logger: Logger = .shared) -> pid_t? {
        guard let program = argv.first else { return nil }
        logger.debug("Running \(argv.joined(separator: " "))\n")
        let pid = fork()
        if pid == 0 {
            ChildProcess.cleanUp(closeOnFork: {})
            // Първо нагоре: input може да е 1, а output 0.
            let standardInput = input.map { fcntl($0, F_DUPFD, 3) }
            let standardOutput = output.map { fcntl($0, F_DUPFD, 3) }
            if let fd = standardInput { dup2(fd, 0) }
            if let fd = standardOutput { dup2(fd, 1) }
            closeInheritedDescriptors()
            if let identity, !identity.assume() || chdir("/") != 0 {
                logger.error("Cannot become user \(identity.user): \(String(cString: strerror(errno)))\n")
                _exit(126)
            }
            executeProgram(argv, environment: environment)
            logger.error("\(program) cannot be executed: \(String(cString: strerror(errno)))\n")
            _exit(127)
        }
        if pid < 0 {
            logger.error("Cannot create a process for \(program)\n")
            return nil
        }
        setpgid(pid, pid)   // и тук, за да няма състезание с детето
        return pid
    }

    /// runAndWait
    public func run(logger: Logger = .shared) -> ProcessResult? {
        start(logger: logger).map(waitForExit)
    }
}

/// Чака `pid`, без да обръща внимание на сигналите.
@discardableResult
func waitForExit(_ pid: pid_t) -> ProcessResult {
    var status: Int32 = 0
    while waitpid(pid, &status, 0) < 0 { if errno != EINTR { break } }
    return ProcessResult(status: status)
}
