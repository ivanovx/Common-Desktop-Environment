import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Reads /proc and /sys of Linux; the tests give another root.
struct SystemFiles: Sendable {
    var root = ""

    /// The start of a file, up to 16 KB: longer command lines are cut.
    func bytes(_ path: String) -> [UInt8]? {
        let descriptor = open(root + path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var failed = false
        let result = [UInt8](unsafeUninitializedCapacity: 16_384) { buffer, count in
            while count < buffer.count {
                let read = read(descriptor, buffer.baseAddress! + count, buffer.count - count)
                if read < 0, errno == EINTR { continue }
                // A process that has just ended.
                if read < 0 { failed = true }
                guard read > 0 else { break }
                count += read
            }
        }
        return failed ? nil : result
    }

    func text(_ path: String) -> String? { bytes(path).map { String(decoding: $0, as: UTF8.self) } }

    func word(_ path: String) -> String? { text(path)?.trimmingCharacters(in: .whitespacesAndNewlines) }

    func number(_ path: String) -> Int? { word(path).flatMap { Int($0) } }

    func names(_ path: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: root + path)) ?? []).sorted()
    }
}

/// The processes of Linux.
struct ProcReader: Sendable {
    var files = SystemFiles()
    var ticksPerSecond = Double(max(1, sysconf(Int32(_SC_CLK_TCK))))

    var pids: [Int32] { files.names("/proc").compactMap { Int32($0) } }

    /// `known` has the last sample: the command line, one more file for each
    /// process, is read only when the process is new or runs another program.
    func entry(_ pid: Int32, known: [ProcessIdentity: ProcessEntry] = [:]) -> ProcessEntry? {
        guard let stat = files.text("/proc/\(pid)/stat").flatMap(Stat.init),
              let status = files.text("/proc/\(pid)/status").map(Status.init), let user = status.user else { return nil }
        let identity = ProcessIdentity(pid: pid, start: stat.start)
        var name = stat.name, command = "[\(stat.name)]"
        if let old = known[identity], old.name.hasPrefix(stat.name), old.user == user {
            (name, command) = (old.name, old.command)
        } else if let line = commandLine(pid), !line.isEmpty {
            (name, command) = (Self.fullName(stat.name, command: line), line)
        }
        return ProcessEntry(
            identity: identity, name: name, command: command, user: user, state: stat.state,
            memory: status.memory * 1024, swap: status.swap * 1024, cpuTime: Double(stat.ticks) / ticksPerSecond,
            isKernel: stat.isKernel)
    }

    func identity(_ pid: Int32) -> ProcessIdentity? {
        files.text("/proc/\(pid)/stat").flatMap(Stat.init).map { ProcessIdentity(pid: pid, start: $0.start) }
    }

    private func commandLine(_ pid: Int32) -> String? {
        files.bytes("/proc/\(pid)/cmdline").map { bytes in
            bytes.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }.joined(separator: " ")
        }
    }

    /// The kernel keeps 15 letters; the command line may have the rest.
    static func fullName(_ name: String, command: String) -> String {
        guard name.utf8.count >= 15, let program = command.split(separator: " ").first?.split(separator: "/").last,
              program.hasPrefix(name) else { return name }
        return String(program)
    }

    struct Stat: Equatable {
        var name: String, state: Character, ticks: Int, start: Int, isKernel: Bool

        /// "12 (a name) S 1 ...": the name may have spaces and brackets.
        init?(_ text: String) {
            guard let open = text.firstIndex(of: "("), let close = text.lastIndex(of: ")"), open < close else { return nil }
            let words = text[text.index(after: close)...].split(whereSeparator: \.isWhitespace)
            guard words.count > 19, let state = words[0].first, let flags = Int(words[6]), let user = Int(words[11]),
                  let system = Int(words[12]), let start = Int(words[19]) else { return nil }
            name = String(text[text.index(after: open)..<close])
            self.state = state
            ticks = user + system
            self.start = start
            isKernel = flags & 0x20_0000 != 0  // PF_KTHREAD
        }
    }

    struct Status: Equatable {
        /// Kilobytes; kernel threads have none.
        var memory = 0, swap = 0
        var user: UInt32?

        init(_ text: String) {
            for line in text.split(separator: "\n") {
                if line.hasPrefix("Uid:") {
                    // real, effective, saved, file system
                    let words = line.split(whereSeparator: \.isWhitespace)
                    user = words.count > 2 ? UInt32(words[2]) : nil
                } else if line.hasPrefix("VmRSS:") {
                    memory = Self.value(line)
                } else if line.hasPrefix("VmSwap:") {
                    swap = Self.value(line)
                }
            }
        }

        private static func value(_ line: Substring) -> Int {
            line.split(whereSeparator: \.isWhitespace).dropFirst().first.flatMap { Int($0) } ?? 0
        }
    }
}
