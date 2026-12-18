// tttrace: traces ToolTalk messages of a session (Session_Trace request to
// ttsession) or of a command it starts (TT_TRACE_SCRIPT in the command's
// environment). Port of bin/tttrace/tttrace.C and tttrace_objs.C.

import Foundation
import ToolTalkCore
import ToolTalkSwift
import ToolTalkTools
#if canImport(Glibc)
import Glibc
#endif

let sessionTraceOp = "Session_Trace"
let traceScriptVariable = "TT_TRACE_SCRIPT"

nonisolated(unsafe) var makeQuit = false
nonisolated(unsafe) var pollTimeout: Int32 = -1
nonisolated(unsafe) var exitStatus: Int32 = 0

func usage() -> Never {
    let p = "tttrace"
    err("""
    Usage: \(p) [-0FCa][-o outfile] [-S session | command [options]]
           \(p) [-e script | -f scriptfile][-S session | command [options]]
     -0		Turn off message tracing in session, or run command
    		without message tracing (i.e. only API tracing)
     -F		Follow all children forked by command or subsequently
    		started in session by ttsession(1)
     -C		Do not trace ToolTalk API calls
     -a		Print all attributes, arguments, and context slots of
    		traced messages.  Default is single-line summary.
     -e script	Read tttracefile(4) settings from script
     -f scriptfile	Read tttracefile(4) settings from scriptfile. "-": stdin.
     -o outfile	Output. "-": stdout. default: stdout for session tracing,
    		stderr (of tttrace) for command tracing
     -S session	Session to trace.  default: see tt_default_session()
     command	ToolTalk client command to invoke and trace
    """)
    exit(1)
}

/// `_Tt_trace_optobj`.
struct TraceOptions {
    enum Form { case none, script, noScript }
    var messageTracing = true
    var follow = false
    var apiCalls = true
    var allAttributes = false
    var scriptInline = false
    var scriptFile = false
    var script = "version 1 "
    var outfile: String?
    var session = ""
    /// 1: -S given, 2: the default session, 0: a command instead.
    var hasSession = 2
    var command: [String] = []
    var form = Form.none
    var pipe = ""
    var environment = ""

    /// 0 fine, 1 usage, 2 fatal.
    mutating func parse(_ arguments: [String]) -> Int {
        var getopt = GetOpt(arguments, "0FCao:e:f:S:")
        while let c = getopt.next() {
            switch c {
            case "0", "F", "C", "a", "o":
                if form == .script { return 1 }
                form = .noScript
                switch c {
                case "0": messageTracing = false
                case "F": follow = true
                case "C": apiCalls = false
                case "a": allAttributes = true
                default: outfile = getopt.argument
                }
            case "e":
                if form == .noScript || scriptFile { return 1 }
                form = .script
                script = getopt.argument ?? ""
                scriptInline = true
            case "f":
                if form == .noScript || scriptInline { return 1 }
                form = .script
                script = ToolFiles.real(getopt.argument ?? "")
                var info = stat()
                if stat(script, &info) != 0 {
                    err("ttrace: \(script): \(ToolLog.errnoText)")
                    return 2
                }
                scriptFile = true
            case "S":
                session = getopt.argument ?? ""
                do {
                    try ToolTalkClient.shared.setDefaultSession(session)
                } catch {
                    err("tttrace: tt_default_session_set:\n\((error as? TtStatus)?.message ?? "\(error)")")
                    exit(1)
                }
                do { _ = try ToolTalkClient.shared.open() } catch {
                    err("tttrace: tt_open:\n\((error as? TtStatus)?.message ?? "\(error)")")
                    exit(1)
                }
                hasSession = 1
            default:
                return 1
            }
        }
        let rest = getopt.rest
        if !rest.isEmpty {
            if hasSession == 1 { return 1 }
            hasSession = 0
            command = rest
        } else if hasSession == 2 {
            _ = try? ToolTalkClient.shared.open()
            session = (try? ToolTalkClient.shared.defaultSession()) ?? ""
        }
        if outfile == nil || outfile == "-" {
            pipe = Self.temporaryName("trace")
            if mkfifo(pipe, S_IWUSR | S_IRUSR) == -1 {
                err("tttrace: mkfifo(\"\(pipe)\"): \(ToolLog.errnoText)")
                exit(2)
            }
        }
        makeEnvironment()
        if form == .none {
            scriptInline = true
            form = .script
        }
        return 0
    }

    static func temporaryName(_ prefix: String) -> String {
        let directory = ProcessInfo.processInfo.environment["TMPDIR"].flatMap { $0.isEmpty ? nil : $0 } ?? "/tmp"
        return "\(directory)/\(prefix)\(getpid())\(UInt32.random(in: 0..<UInt32.max) % 100_000)"
    }

    /// `mkenvstr`.
    mutating func makeEnvironment() {
        if let value = ProcessInfo.processInfo.environment[traceScriptVariable], form == .none {
            environment = value
            form = script.hasPrefix("/") || script.hasPrefix(".") ? .noScript : .script
            return
        }
        if !scriptFile {
            if outfile == nil || outfile == "-" {
                if !pipe.isEmpty { script = "> \(pipe); " + script }
            } else if let outfile, !outfile.isEmpty {
                if !script.isEmpty { script += "; " }
                script += "> \(outfile)"
            }
        }
        if !scriptInline && !scriptFile {
            if !messageTracing { script += "; states none" }
            if follow { script += "; follow on" }
            if !apiCalls { script += "; functions none" }
            if allAttributes { script += "; attributes all" }
            scriptInline = true
        }
        environment = script
    }

    /// `script()`: 1 inline, 2 a file, 0 neither.
    func traceScript() -> (Int, String) {
        if !messageTracing { return (1, "states none") }
        return (scriptInline ? 1 : scriptFile ? 2 : 0, script)
    }
}

func installSignalHandlers() {
    let handler: @convention(c) (Int32) -> Void = { sig in
        switch sig {
        case SIGCHLD:
            var status: Int32 = 0
            let child = waitpid(-1, &status, WNOHANG)
            if child > 0, status & 0x7f == 0 {
                exitStatus = (status >> 8) & 0xff
                pollTimeout = 2
                makeQuit = true
            }
        case SIGTERM, SIGINT:
            makeQuit = true
        default:
            break
        }
    }
    for sig in [SIGHUP, SIGTERM, SIGINT, SIGUSR1, SIGUSR2, SIGCHLD, SIGPIPE] {
        var action = sigaction()
        action.__sigaction_handler.sa_handler = handler
        sigemptyset(&action.sa_mask)
        if sigaction(sig, &action, nil) != 0 { perror(": _tt_sigset(SIG)") }
    }
}

/// `do_fork`: run the command with SIGHUP ignored and only stdio open.
func startCommand(_ command: [String], environment: String) -> pid_t {
    var actions = posix_spawn_file_actions_t()
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }
    var attributes = posix_spawnattr_t()
    posix_spawnattr_init(&attributes)
    defer { posix_spawnattr_destroy(&attributes) }
    // Other signals get their default action back; SIGHUP stays ignored.
    var defaults = sigset_t()
    sigemptyset(&defaults)
    for sig in [SIGTERM, SIGINT, SIGUSR1, SIGUSR2, SIGCHLD, SIGPIPE] { sigaddset(&defaults, sig) }
    posix_spawnattr_setsigdefault(&attributes, &defaults)
    posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSIGDEF))
    var environ = ProcessInfo.processInfo.environment
    environ[traceScriptVariable] = environment
    let envp = environ.map { strdup("\($0.key)=\($0.value)") } + [nil]
    let argv = command.map { strdup($0) } + [nil]
    defer { (envp + argv).forEach { free($0) } }
    let previous = signal(SIGHUP, SIG_IGN)
    var pid: pid_t = 0
    let rc = posix_spawnp(&pid, command[0], &actions, &attributes, argv, envp)
    signal(SIGHUP, previous)
    if rc != 0 {
        err("tttrace: \(command[0]): \(String(cString: strerror(rc)))")
        exit(1)
    }
    return pid
}

/// `send_session_trace`: ask ttsession to trace, and to stop when we exit.
func sendSessionTrace(_ options: TraceOptions) {
    let client = ToolTalkClient.shared
    do {
        _ = try client.joinSession(options.session)
        let message = try client.createMessage(.request, scope: .session, op: sessionTraceOp)
        message.addArg(.in, "string", nil)
        let (kind, text) = options.traceScript()
        if kind == 1 { try message.setArg(0, .bytes(Array(text.utf8) + [0])) }
        if kind == 2 { message.setFile(text) }
        message.addCallback { m, _ in
            let status = TtStatus(m.status)
            if status == .errNoMatch {
                err("tttrace: session <\(m.session?.id ?? "")> does not support Session_Trace.  Use kill -USR1 instead. See ttsession(1).")
                exit(5)
            } else if status != .ok {
                err("tttrace: Session_Trace: \(status.message)")
                exit(2)
            }
            return .processed
        }
        try message.send()
    } catch {
        err("tttrace: tt_message_send(): \((error as? TtStatus)?.message ?? "\(error)")")
        exit(2)
    }
    if let fd = try? client.fileDescriptor() {
        var p = pollfd(fd: fd, events: Int16(POLLIN | POLLPRI), revents: 0)
        if poll(&p, 1, 180) == -1 {
            err("tttrace: Session_Trace: \(String(cString: strerror(ETIMEDOUT)))")
            exit(2)
        }
        _ = try? client.receive()
    }
    // Make sure the stop-tracing message is sent upon exit.
    if let stop = try? client.createMessage(.request, scope: .session, op: sessionTraceOp) {
        stop.addArg(.in, "string", "version 1; states none; functions none")
        _ = try? stop.sendOnExit()
    }
}

/// `tail_pipe`: copy the FIFO to `sink` until the command or session ends.
func tailPipe(_ fd: Int32, pipe: String, child: pid_t, sink: Int32) -> Int32 {
    if pipe.isEmpty {
        while true {
            let waited = waitpid(child, nil, 0)
            if waited < 0 && errno == EINTR { continue }
            if waited < 0 && errno != ECHILD { perror("tttrace: waitpid()") }
            break
        }
        return exitStatus
    }
    let ttfd = (try? ToolTalkClient.shared.fileDescriptor()) ?? -1
    var buffer = [UInt8](repeating: 0, count: 255)
    var quit = false
    func drain() {
        while true {
            let n = read(fd, &buffer, buffer.count)
            if n <= 0 { break }
            _ = write(sink, buffer, n)
        }
    }
    while !quit {
        var fds = [pollfd(fd: fd, events: Int16(POLLIN), revents: 0),
                   pollfd(fd: ttfd, events: Int16(POLLIN), revents: 0)]
        let ready = poll(&fds, ttfd >= 0 ? 2 : 1, pollTimeout == -1 ? -1 : pollTimeout * 1000)
        if ready < 0 {
            if errno != EINTR {
                perror("tttrace: poll()")
                exitStatus = 2
                quit = true
            } else if makeQuit {
                quit = true
            }
            continue
        }
        if ready == 0 { quit = true; continue }
        if fds[0].revents & Int16(POLLHUP) != 0 {
            if makeQuit {
                drain()
                quit = true
            } else if child > 0, waitpid(child, nil, WNOHANG) == child {
                drain()
                quit = true
            } else {
                // Tracing is stopped for now; look again later.
                sleep(1)
            }
        } else if fds[0].revents & Int16(POLLIN) != 0 {
            if makeQuit {
                drain()
                quit = true
            } else {
                let n = read(fd, &buffer, buffer.count)
                if n > 0 { _ = write(sink, buffer, n) }
            }
        }
        if ttfd >= 0, fds[1].revents & Int16(POLLIN) != 0 {
            do { _ = try ToolTalkClient.shared.receive() } catch TtStatus.errNoMP { quit = true } catch {}
        }
    }
    close(fd)
    return exitStatus
}

// MARK: - main

ToolLog.program = "tttrace"
setlocale(LC_ALL, "")
installSignalHandlers()
var options = TraceOptions()
switch options.parse(CommandLine.arguments) {
case 0: break
case 1: usage()
default: exit(2)
}
var pipeFD: Int32 = -1
var status: Int32 = 0
if !options.pipe.isEmpty {
    pipeFD = open(options.pipe, O_RDONLY | O_NONBLOCK)
    if pipeFD < 0 {
        perror("tttrace: \(options.pipe)")
        status = 2
    }
}
if status == 0 {
    var child: pid_t = 0
    var sink = STDERR_FILENO
    if options.hasSession != 0 {
        sendSessionTrace(options)
        sink = STDOUT_FILENO
    } else if !options.command.isEmpty {
        child = startCommand(options.command, environment: options.environment)
    } else {
        exit(2)
    }
    if options.outfile == "-" { sink = STDOUT_FILENO }
    status = tailPipe(pipeFD, pipe: options.pipe, child: child, sink: sink)
    if pipeFD >= 0, unlink(options.pipe) != 0 { perror("tttrace: \(options.pipe)") }
}
exit(status)
