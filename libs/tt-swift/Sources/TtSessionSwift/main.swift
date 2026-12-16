import Foundation
import ToolTalkSwift
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

let args = CommandLine.arguments
let socketPath: String
if let index = args.firstIndex(of: "--socket"), args.indices.contains(index + 1) {
    socketPath = args[index + 1]
} else if let configured = ProcessInfo.processInfo.environment["TOOLTALK_SOCKET"] {
    socketPath = configured
} else if let runtime = ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"] {
    socketPath = "\(runtime)/tooltalk-\(getuid()).sock"
} else {
    socketPath = "\(NSHomeDirectory())/.tt/session.sock"
}

do {
    try ToolTalkBroker(socketPath: socketPath).run()
} catch {
    FileHandle.standardError.write(Data("ttsession-swift: \(error.localizedDescription)\n".utf8))
    exit(EXIT_FAILURE)
}
