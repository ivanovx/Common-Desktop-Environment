// The error log of the session (DtSvc MsgLog.c).

import Foundation

public final class MessageLog: @unchecked Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case information = "INFORMATION", standardError = "STDERR", debug = "DEBUG", warning = "WARNING", error = "ERROR"
    }

    public typealias Handler = @Sendable (_ program: String, _ kind: Kind, _ message: String) -> Void

    public static let shared = MessageLog()

    private let lock = NSLock()
    private let environment: Environment
    private var replacement: Handler?
    public let program: String

    public init(program: String? = nil, environment: Environment = ProcessInfo.processInfo.environment) {
        self.program = program ?? ((CommandLine.arguments.first ?? "dt") as NSString).lastPathComponent
        self.environment = environment
    }

    /// Takes the messages instead of the file; nil goes back to it.
    public func setHandler(_ handler: Handler?) { lock.withLock { replacement = handler } }

    /// Where a message can go, best first.
    public var candidates: [String] {
        var result = [environment.home + "/.dt/errorlog"]
        if let session = environment.nonEmpty("DTUSERSESSION") { result.append("/var/dt/tmp/\(session)/errorlog") }
        for name in [environment.nonEmpty("LOGNAME"), environment.nonEmpty("USER"), NSUserName()].compactMap({ $0 })
        where !name.isEmpty && !name.contains("/") { result.append("/tmp/\(name).errorlog") }
        return result
    }

    /// The log, opened for appending; a command's standard error can go
    /// there too. The caller closes it.
    public func open() -> Int32? {
        for path in candidates {
            // In /tmp somebody else could have put a link there.
            let flags = O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC | O_NONBLOCK | (path.hasPrefix("/tmp/") ? O_NOFOLLOW : 0)
            #if canImport(Glibc)
            let fd = Glibc.open(path, flags, 0o644)
            #else
            let fd = Foundation.open(path, flags, 0o644)
            #endif
            if fd >= 0 { return fd }
        }
        return nil
    }

    public func log(_ kind: Kind, _ message: String) {
        if let handler = lock.withLock({ replacement }) { return handler(program, kind, message) }
        let text = Self.format(program: program, kind: kind, message: message, pid: getpid(), time: time(nil))
        let fd = open()
        defer { if let fd { close(fd) } }
        var bytes = Array(text.utf8)[...]
        while !bytes.isEmpty {
            let written = bytes.withUnsafeBytes { write(fd ?? STDERR_FILENO, $0.baseAddress, $0.count) }
            if written < 0, errno == EINTR { continue }
            guard written > 0 else { break }
            bytes = bytes.dropFirst(written)
        }
    }

    static func format(program: String, kind: Kind, message: String, pid: pid_t, time: time_t) -> String {
        var time = time, buffer = [CChar](repeating: 0, count: 64)
        ctime_r(&time, &buffer)
        let separator = message.hasSuffix("\n") ? "" : "\n"
        let number = Kind.allCases.firstIndex(of: kind) ?? 0
        return "*** \(kind.rawValue)(\(number)): \(program): PID \(pid): \(String(cString: buffer))\(message)\(separator)\n"
    }
}
