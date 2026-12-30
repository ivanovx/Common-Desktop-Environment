import DtTermSystem
import Foundation
import Glibc

final class PTYProcess {
    let master: Int32
    let pid: pid_t
    private var pendingInput: [UInt8] = []
    var hasPendingInput: Bool { !pendingInput.isEmpty }

    init(command: [String], columns: Int, rows: Int, loginShell: Bool = false, terminalName: String) throws {
        var masterFD: Int32 = -1
        var slaveFD: Int32 = -1
        var size = winsize(ws_row: UInt16(clamping: rows), ws_col: UInt16(clamping: columns), ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&masterFD, &slaveFD, nil, nil, &size) == 0 else { throw POSIXError(.EIO) }
        let child = fork()
        guard child >= 0 else { _ = close(masterFD); _ = close(slaveFD); throw POSIXError(.EAGAIN) }
        if child == 0 {
            _ = close(masterFD)
            _ = setsid()
            _ = dtterm_set_controlling_tty(slaveFD)
            _ = dup2(slaveFD, STDIN_FILENO); _ = dup2(slaveFD, STDOUT_FILENO); _ = dup2(slaveFD, STDERR_FILENO)
            if slaveFD > STDERR_FILENO { _ = close(slaveFD) }
            _ = setenv("TERM", terminalName, 1)
            // Those of the terminal that dtterm was started from.
            _ = unsetenv("COLUMNS"); _ = unsetenv("LINES")
            _ = setenv("COLORTERM", "truecolor", 1)
            let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/sh"
            if command.isEmpty {
                let argumentZero = loginShell ? "-" + URL(fileURLWithPath: shell).lastPathComponent : shell
                let shellArg0 = strdup(argumentZero)!
                let interactive = loginShell ? nil : strdup("-i")
                var argv: [UnsafeMutablePointer<CChar>?] = [shellArg0, interactive, nil]
                argv.withUnsafeMutableBufferPointer { args in _ = execv(shell, args.baseAddress!) }
                free(shellArg0)
                if let interactive { free(interactive) }
            } else {
                let argv = command.map { strdup($0) } + [nil]
                command[0].withCString { executable in
                    argv.withUnsafeBufferPointer { args in _ = execvp(executable, args.baseAddress!) }
                }
            }
            _exit(127)
        }
        _ = close(slaveFD)
        let oldFlags = fcntl(masterFD, F_GETFL)
        _ = fcntl(masterFD, F_SETFL, oldFlags | O_NONBLOCK)
        master = masterFD; pid = child
    }

    func write(_ bytes: [UInt8]) {
        pendingInput.append(contentsOf: bytes)
        flushPendingInput()
    }

    func flushPendingInput() {
        while !pendingInput.isEmpty {
            let amount = pendingInput.withUnsafeBytes { raw in
                Glibc.write(master, raw.baseAddress, raw.count)
            }
            if amount > 0 { pendingInput.removeFirst(amount) }
            else if amount < 0 && errno == EINTR { continue }
            else { break }
        }
    }

    func resize(columns: Int, rows: Int) {
        var size = winsize(ws_row: UInt16(clamping: rows), ws_col: UInt16(clamping: columns), ws_xpixel: 0, ws_ypixel: 0)
        _ = dtterm_set_window_size(master, &size)
    }

    /// A program that writes without end must leave time for the window.
    private static let readLimit = 256 * 1024
    private var chunk = [UInt8](repeating: 0, count: 65_536)
    /// The last read stopped at the limit; there can be more at once.
    private(set) var hasMoreOutput = false
    /// Nobody has the terminal open any more: there is nothing to wait for.
    private(set) var isAtEnd = false

    /// What the command wrote, up to `readLimit` bytes.
    func readAvailable() -> [UInt8] {
        var result: [UInt8] = []
        hasMoreOutput = false
        while true {
            let count = chunk.withUnsafeMutableBytes { Glibc.read(master, $0.baseAddress, $0.count) }
            if count > 0 {
                result.append(contentsOf: chunk[..<count])
                guard result.count < Self.readLimit else { hasMoreOutput = true; break }
                continue
            }
            if count < 0 && errno == EINTR { continue }
            isAtEnd = count == 0 || errno != EAGAIN
            break
        }
        return result
    }

    /// Whether the command has ended. Programs that it left behind can
    /// still have the terminal open.
    private(set) var hasEnded = false

    /// Collects the children that ended, other terminals among them.
    func checkForEnd() {
        while true {
            let child = waitpid(-1, nil, WNOHANG)
            guard child > 0 else { return }
            if child == pid { hasEnded = true }
        }
    }

    func terminate() {
        // After its end the number can belong to another process.
        if !hasEnded { _ = kill(pid, SIGHUP) }
    }

    deinit { _ = close(master) }
}
