import Foundation
import ToolTalkSwift
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

let args = CommandLine.arguments
func option(_ name: String) -> String? {
    guard let index = args.firstIndex(of: name), args.indices.contains(index + 1) else { return nil }
    return args[index + 1]
}

let brokerPath: String
if let configured = option("--socket") {
    brokerPath = configured
} else if let configured = ProcessInfo.processInfo.environment["TOOLTALK_SOCKET"] {
    brokerPath = configured
} else if let runtime = ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"] {
    brokerPath = "\(runtime)/tooltalk-\(getuid()).sock"
} else {
    brokerPath = "\(NSHomeDirectory())/.tt/session.sock"
}

do {
    let uid = getuid()
    let pid = Int(getpid())
    let defaultProgram = UInt32(0x20000000 + (pid & 0x0fffffff))
    let program = UInt32(option("--rpc-program") ?? ProcessInfo.processInfo.environment["TOOLTALK_RPC_PROGRAM"] ?? "\(defaultProgram)") ?? 0
    guard program != 0 else { throw ToolTalkError.protocolError("invalid --rpc-program") }
    var hostname = [CChar](repeating: 0, count: 256)
    let hostnameResult = hostname.withUnsafeMutableBufferPointer { buffer in
        gethostname(buffer.baseAddress!, buffer.count)
    }
    guard hostnameResult == 0 else {
        throw ToolTalkError.connectionFailed("gethostname failed")
    }
    let host = String(cString: hostname)
    let authStore = try ToolTalkICEAuthStore(program: program, authLevel: 1, host: host, rpcVersion: 4)
    defer { authStore.revoke() }
    let sessionID = ProcessInfo.processInfo.environment["TOOLTALK_SESSION_ID"]
        ?? "01 \(pid) \(program) 1 1 \(uid) \(host) 4"
    let rpcPath = option("--rpc-socket") ?? ToolTalkLegacySocketAddress.path(sessionID: sessionID)
    let service = ToolTalkRPCService(sessionID: sessionID)
    let rpcServer = try ToolTalkRPCServer(socketPath: rpcPath, sessionID: sessionID,
                                           program: program, version: 4,
                                           authentication: .iceAuth(cookie: authStore.cookie),
                                           typedHandler: service.dispatch)
    let broker = try ToolTalkBroker(socketPath: brokerPath)

    // Keep the legacy ONC-RPC endpoint and the interim Swift client endpoint
    // alive in the same session process. The session string is the value CDE
    // clients discover through the _SUN_TT_SESSION root property.
    Thread.detachNewThread {
        do { try rpcServer.run() }
        catch { FileHandle.standardError.write(Data("ttsession-swift: RPC listener: \(error.localizedDescription)\n".utf8)) }
    }
    Thread.detachNewThread {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xprop")
        process.arguments = ["-root", "-f", "_SUN_TT_SESSION", "8s", "-set", "_SUN_TT_SESSION", sessionID,
                             "-f", "TT_SESSION", "8s", "-set", "TT_SESSION", sessionID]
        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                FileHandle.standardError.write(Data("ttsession-swift: could not publish _SUN_TT_SESSION (xprop exit \(process.terminationStatus))\n".utf8))
            }
        } catch {
            FileHandle.standardError.write(Data("ttsession-swift: could not publish _SUN_TT_SESSION: \(error.localizedDescription)\n".utf8))
        }
    }
    FileHandle.standardError.write(Data("ttsession-swift: session=\(sessionID) RPC=\(rpcPath) broker=\(brokerPath)\n".utf8))
    try broker.run()
} catch {
    FileHandle.standardError.write(Data("ttsession-swift: \(error.localizedDescription)\n".utf8))
    exit(EXIT_FAILURE)
}
