import CX11
import MotifGraphics
import DtwmCore
import Dispatch
import Foundation
#if canImport(Glibc)
import Glibc
#endif

final class ProcessControl {
    private let shutdownRequests: [() -> Void]
    private let lock = NSLock()
    private var restart = false

    init(managers: [WindowManager]) {
        shutdownRequests = managers.map { manager in
            { [weak manager] in manager?.requestSignalShutdown() }
        }
    }

    var restartRequested: Bool {
        lock.lock()
        defer { lock.unlock() }
        return restart
    }

    func requestQuit() {
        shutdownRequests.forEach { $0() }
    }

    func requestRestart() {
        lock.lock()
        restart = true
        lock.unlock()
        requestQuit()
    }

    func restartProcess() throws {
        guard let executable = CommandLine.arguments.first else {
            throw WMCommandLineError("cannot determine executable for restart")
        }
        let arguments = [executable] + Array(CommandLine.arguments.dropFirst())
        var argv = arguments.map { strdup($0) }
        argv.append(nil)
        let status = argv.withUnsafeMutableBufferPointer { buffer -> Int32 in
            guard let base = buffer.baseAddress, let program = base[0] else { return -1 }
            return execvp(program, base)
        }
        let message = String(cString: strerror(errno))
        for argument in argv { if let argument { free(argument) } }
        throw WMCommandLineError("cannot restart \(executable): \(message) (exec status \(status))")
    }
}
