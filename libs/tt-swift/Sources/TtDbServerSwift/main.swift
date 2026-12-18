// rpc.ttdbserver in Swift (bin/ttdbserverd/db_server_svc.C).
//
//   -v          print the version and exit
//   -m dir      DTMOUNTPOINT for the file name mapping
//   -n          no access checking
//   -S          stay in the foreground and log to stderr
//   -G          forget the sessions that no longer run, then exit
//   -D dir      keep every partition's database in dir (an addition: the
//               original always uses <partition>/TT_DB, which needs root)
//   -t, -d      accepted and ignored, as by the original
//
// Started by inetd or systemd with a listening socket on descriptor 0 it
// serves that socket; otherwise it listens itself and registers program
// 100083 version 1 with rpcbind.

import Foundation
import ToolTalkCore
import ToolTalkDatabase

setvbuf(stdout, nil, _IOLBF, 0)
signal(SIGPIPE, SIG_IGN)

var directory: String?
var checking = true
var foreground = false
var collectOnly = false

var arguments = CommandLine.arguments.dropFirst()
func usage() -> Never {
    FileHandle.standardError.write(Data("""
        usage: rpc.ttdbserver-swift [-S] [-n] [-m DTMOUNTPOINT] [-D directory]
               rpc.ttdbserver-swift -G
               rpc.ttdbserver-swift -v

        """.utf8))
    exit(2)
}

while let argument = arguments.popFirst() {
    switch argument {
    case "-v":
        print("rpc.ttdbserver-swift (ToolTalk database server, protocol 100083 v1)")
        exit(0)
    case "-m":
        guard let value = arguments.popFirst() else { usage() }
        setenv("DTMOUNTPOINT", value, 1)
    case "-n": checking = false
    case "-S": foreground = true
    case "-G": collectOnly = true
    case "-D":
        guard let value = arguments.popFirst() else { usage() }
        directory = value
    case "-t", "-d": break
    default: usage()
    }
}

let service = DatabaseService(directory: directory, accessChecking: checking)
service.log = { message in
    if foreground { FileHandle.standardError.write(Data("rpc.ttdbserver-swift: \(message)\n".utf8)) }
    else { syslogMessage(message) }
}

func syslogMessage(_ message: String) {
    withVaList([message]) { vsyslog(LOG_ERR, "%s", $0) }
}

service.openExisting()

if collectOnly {
    service.collectGarbage()
    service.flush()
    exit(0)
}

let inherited = ListeningSocket.adopt(fd: 0)
let listener: ListeningSocket
do {
    listener = try inherited ?? ListeningSocket.tcp()
} catch {
    service.log("cannot listen: \(error)")
    exit(1)
}

if inherited == nil {
    Portmapper.unset(program: TtDatabaseProtocol.program, version: TtDatabaseProtocol.version)
    let registered = (try? Portmapper.set(program: TtDatabaseProtocol.program, version: TtDatabaseProtocol.version,
                                          port: listener.port)) ?? false
    guard registered else {
        service.log("cannot register program \(TtDatabaseProtocol.program) with rpcbind")
        exit(1)
    }
}

func shutDown() -> Never {
    service.flush()
    if inherited == nil { Portmapper.unset(program: TtDatabaseProtocol.program, version: TtDatabaseProtocol.version) }
    exit(0)
}

var signalSources: [DispatchSourceSignal] = []
for number in [SIGTERM, SIGINT, SIGHUP] {
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler { shutDown() }
    source.resume()
    signalSources.append(source)
}

// Sessions that died leave their names on files: look every hour.
let collector = DispatchSource.makeTimerSource(queue: .global())
collector.schedule(deadline: .now() + 3600, repeating: 3600)
collector.setEventHandler { service.collectGarbage() }
collector.resume()

let acceptor = Thread {
    while let client = listener.accept() {
        client.setNoDelay()
        let worker = Thread { service.serve(client) }
        worker.stackSize = 512 << 10
        worker.start()
    }
    shutDown()
}
acceptor.start()
dispatchMain()
