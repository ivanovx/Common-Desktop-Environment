// Shared pieces of the ToolTalk command line tools (bin/*): the
// `_tt_syslog` style diagnostics, POSIX getopt, and small file helpers.

import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// `_tt_openlog` + `_tt_syslog(sink, ...)`: "prog[pid]: message" on a
/// stream; nothing at all once `silent` is set (as `_tt_global->silent`).
public enum ToolLog {
    nonisolated(unsafe) public static var program = "tooltalk"
    nonisolated(unsafe) public static var silent = false

    public static func open(_ argv0: String) {
        program = (argv0 as NSString).lastPathComponent
    }

    public static var prefix: String { "\(program)[\(getpid())]: " }

    public static func error(_ text: String) { write(stderr, prefix + text) }
    public static func info(_ text: String) { write(stdout, prefix + text) }

    /// Unprefixed output (fprintf).
    public static func write(_ sink: UnsafeMutablePointer<FILE>, _ text: String, newline: Bool = true) {
        if silent { return }
        fputs(newline ? text + "\n" : text, sink)
        fflush(sink)
    }

    /// `%m`.
    public static var errnoText: String { String(cString: strerror(errno)) }
}

/// Plain stdout printing that ignores `silent` (printf in the tools).
public func out(_ text: String, newline: Bool = true) {
    fputs(newline ? text + "\n" : text, stdout)
}

public func err(_ text: String, newline: Bool = true) {
    fputs(newline ? text + "\n" : text, stderr)
}

/// POSIX `getopt`: options in `spec` ("ab:c"), stops at the first non
/// option or "--". `next()` returns nil at the end; unknown options and
/// missing arguments come back as "?".
public struct GetOpt {
    public private(set) var arguments: [String]
    public private(set) var index = 1
    private var position = 1
    private let spec: String
    public var argument: String?

    public init(_ arguments: [String], _ spec: String) {
        self.arguments = arguments
        self.spec = spec
    }

    /// Operands left after the options.
    public var rest: [String] { Array(arguments.dropFirst(index)) }

    public mutating func next() -> Character? {
        argument = nil
        guard index < arguments.count else { return nil }
        let word = Array(arguments[index])
        if position == 1 {
            if word.count < 2 || word[0] != "-" { return nil }
            if word == ["-", "-"] { index += 1; return nil }
        }
        let option = word[position]
        position += 1
        guard let at = spec.firstIndex(of: option), option != ":" else {
            advanceIfDone(word)
            err("\(ToolLog.program): illegal option -- \(option)")
            return "?"
        }
        let takesArgument = spec.index(after: at) < spec.endIndex && spec[spec.index(after: at)] == ":"
        if takesArgument {
            if position < word.count {
                argument = String(word[position...])
                index += 1
            } else if index + 1 < arguments.count {
                argument = arguments[index + 1]
                index += 2
            } else {
                index += 1
                position = 1
                err("\(ToolLog.program): option requires an argument -- \(option)")
                return "?"
            }
            position = 1
        } else {
            advanceIfDone(word)
        }
        return option
    }

    private mutating func advanceIfDone(_ word: [Character]) {
        if position >= word.count { index += 1; position = 1 }
    }
}

public enum ToolFiles {
    public static func isDirectory(_ path: String) -> Bool {
        var st = stat()
        return stat(path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFDIR
    }

    public static func exists(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0
    }

    public static func read(_ path: String) -> [UInt8]? {
        FileManager.default.contents(atPath: path).map { [UInt8]($0) }
    }

    public static func readAll(_ handle: FileHandle) -> [UInt8] {
        [UInt8](handle.readDataToEndOfFile())
    }

    /// Writes `bytes` to `path` ("-" is stdout). Returns errno or 0.
    @discardableResult
    public static func write(_ bytes: [UInt8], to path: String) -> Int32 {
        if path == "-" {
            FileHandle.standardOutput.write(Data(bytes))
            return 0
        }
        let fd = Glibc.open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o666)
        if fd < 0 { return errno }
        defer { close(fd) }
        var done = 0
        while done < bytes.count {
            let n = bytes[done...].withUnsafeBytes { Glibc.write(fd, $0.baseAddress, $0.count) }
            if n < 0 { if errno == EINTR { continue }; return errno }
            done += n
        }
        return 0
    }

    /// The real path of `path`, or the path itself when it cannot be resolved.
    public static func real(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}

/// Version line printed by every tool's -v (`_TT_PRINT_VERSIONS`).
public enum ToolVersion {
    public static let tooltalk = "1.3"
    public static func print(_ program: String) {
        out("\(program) version: \(tooltalk)\nToolTalk library version: \(tooltalk) (tt-swift)")
    }
}
