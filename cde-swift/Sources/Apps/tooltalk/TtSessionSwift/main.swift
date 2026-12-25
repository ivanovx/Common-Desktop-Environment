// ttsession: the ToolTalk message server (bin/ttsession/mp_server.C).

import Foundation
import ToolTalkCore
import ToolTalkServer

let program = (CommandLine.arguments.first as NSString?)?.lastPathComponent ?? "ttsession"

func complain(_ text: String) { FileHandle.standardError.write(Data("\(program): \(text)\n".utf8)) }

func usage() -> Never {
    FileHandle.standardError.write(Data("""

    Usage: ttsession [-a cookie|unix|none][-d display][-spStvhNX][-c command]
     -c [command]   start a process tree session, and run command in it.
                    Subsequent options are passed to command. Default: $SHELL
     -p             start a process tree session, and print its id
     -d display     start an X session on display

     -a cookie|unix|none   set server authentication level
     -s             silent. Don't print out any warnings
     -S             don't fork into the background
     -N             maximize the number of clients allowed
     -t             turn on message tracing
     -X             use XDR databases for static types (default)

     -v             print out version number
     -h             print out this message

    Signal interface:
     kill -USR1 ttsession_pid   toggle message tracing
     kill -USR2 ttsession_pid   re-read static types

    """.utf8))
    exit(1)
}

/// Names the pipe on which a background child reports that it serves.
let readyVariable = "TT_SESSION_READY_FD"

let environment = ProcessInfo.processInfo.environment
var display = environment["DISPLAY"].flatMap { $0.isEmpty ? nil : $0 }
var processTree = false, printID = false, background = true, silent = false, traceAtStart = false
var maximizeClients = false
var command: [String]?
var auth = environment["TOOLTALK_AUTH_LEVEL"]

var arguments = Array(CommandLine.arguments.dropFirst())
parsing: while let argument = arguments.first, argument.count > 1, argument.hasPrefix("-") {
    arguments.removeFirst()
    if argument == "--" { break }
    var letters = Substring(argument.dropFirst())
    while let letter = letters.popFirst() {
        /// The value of an option that takes one: the rest or the next word.
        func value() -> String {
            defer { letters = "" }
            if !letters.isEmpty { return String(letters) }
            guard !arguments.isEmpty else { usage() }
            return arguments.removeFirst()
        }
        switch letter {
        case "A": _ = value() // the limit on messages was never enforced
        case "a": auth = value()
        case "S": background = false
        case "s": silent = true
        case "v":
            print("\(program) (Swift) ToolTalk RPC version \(TtProtocol.rpcVersion), XDR version \(TtProtocol.xdrVersion)")
            exit(0)
        case "c":
            processTree = true
            background = false
            command = arguments.isEmpty ? [environment["SHELL"] ?? "/bin/sh"] : arguments
            arguments = []
            break parsing
        case "d": display = value()
        case "t": traceAtStart = true
        case "p": processTree = true; printID = true
        case "X", "E": break // the Classing Engine never existed here
        case "N": maximizeClients = true
        default: usage()
        }
    }
}

let authLevel: TtAuthLevel
switch auth {
case nil, "cookie": authLevel = .iceAuth
case "unix": authLevel = .unix
case "none": authLevel = .none
default:
    if auth == "des" { complain("DES authentication is not supported") }
    usage()
}
guard processTree || display != nil else {
    complain("No scope to manage. Use -c, -p, -d, or set $DISPLAY.")
    exit(1)
}
if processTree, !background, !printID, command == nil { usage() }

// Background mode: a second copy becomes the server, this one waits for word
// that it is ready. (A process with threads cannot simply fork.)
if background, environment[readyVariable] == nil {
    var pipeFDs: [Int32] = [0, 0]
    guard pipe(&pipeFDs) == 0 else { complain("pipe: \(String(cString: strerror(errno)))"); exit(1) }
    _ = fcntl(pipeFDs[0], F_SETFD, FD_CLOEXEC)
    let executable = (try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe")) ?? CommandLine.arguments[0]
    guard let child = ChildProcess.spawn([executable] + CommandLine.arguments.dropFirst(),
                                         adding: [readyVariable: String(pipeFDs[1])],
                                         searchPath: true, newGroup: true, passing: pipeFDs[1]) else {
        complain("cannot start the server process")
        exit(1)
    }
    close(pipeFDs[1])
    let message = FileHandle(fileDescriptor: pipeFDs[0]).readDataToEndOfFile()
    if !message.isEmpty {
        if printID { FileHandle.standardOutput.write(message) }
        exit(0)
    }
    let status = ChildProcess.wait(child)
    // 2 means that a session was running already; that is not an error.
    if status != 2 { complain("child ttsession exited with status \(status)") }
    exit(status)
}

let readyFD = environment[readyVariable].flatMap { Int32($0) }
if let readyFD { _ = fcntl(readyFD, F_SETFD, FD_CLOEXEC) }
unsetenv(readyVariable)

if maximizeClients {
    var limit = rlimit()
    getrlimit(__rlimit_resource_t(RLIMIT_NOFILE.rawValue), &limit)
    limit.rlim_cur = limit.rlim_max
    if setrlimit(__rlimit_resource_t(RLIMIT_NOFILE.rawValue), &limit) != 0, !silent {
        complain("cannot maximize clients because \(String(cString: strerror(errno)))")
    }
}

// Signals are taken by one thread with sigwait, so block them before any
// other thread exists.
signal(SIGPIPE, SIG_IGN)
var handled = sigset_t()
sigemptyset(&handled)
for number in [SIGHUP, SIGINT, SIGTERM, SIGUSR1, SIGUSR2] { sigaddset(&handled, number) }
pthread_sigmask(SIG_BLOCK, &handled, nil)
if !background, command == nil { setpgid(0, 0) }

let session: ToolTalkSession
do {
    session = try ToolTalkSession(scope: processTree ? .processTree : .x11(display: display!), authLevel: authLevel)
} catch let status as TtStatus where status == .errSession {
    if !silent { complain("Found another session running on \(display ?? "this display")") }
    exit(2)
} catch {
    complain("\(error)")
    exit(1)
}

let quiet = silent
session.start { if !quiet { complain($0) } }
if traceAtStart { session.router.trace.configure(environment["_SUN_TTSESSION_TRACE_SCRIPT"] ?? "") }

let sessionEnvironment = [TtProtocol.cdeXatomName: session.address, TtProtocol.xatomName: session.address]
var commandPID: pid_t = 0
if let readyFD {
    let line = Array((session.address + "\n").utf8)
    _ = write(readyFD, line, line.count)
    close(readyFD)
} else if printID {
    print(session.address)
    fflush(stdout)
}
if let command {
    guard let pid = ChildProcess.spawn(command, adding: sessionEnvironment, searchPath: true) else {
        complain("cannot run \(command[0])")
        session.stop()
        exit(1)
    }
    commandPID = pid
    ChildProcess.onExit(of: pid) { status in
        session.stop()
        exit(status)
    }
}
session.onDesktopExit {
    session.stop()
    exit(0)
}

while true {
    var number: Int32 = 0
    guard sigwait(&handled, &number) == 0 else { continue }
    switch number {
    case SIGUSR1: session.router.trace.toggle()
    case SIGUSR2: session.reloadTypes()
    case SIGHUP: break
    default:
        if commandPID > 0 { kill(commandPID, SIGINT) }
        session.stop()
        exit(1)
    }
}
