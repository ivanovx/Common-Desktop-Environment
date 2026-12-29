#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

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

    private static func words(_ line: Substring.UTF8View) -> [Substring.UTF8View] {
        line.split { $0 == UInt8(ascii: " ") || (9...13).contains($0) }
    }

    struct Stat: Equatable {
        var name: String, state: Character, ticks: Int, start: Int, isKernel: Bool

        /// "12 (a name) S 1 ...": the name may have spaces and brackets.
        init?(_ text: String) {
            // Bytes, not Characters: this runs for every process at each refresh.
            let bytes = text.utf8
            guard let open = bytes.firstIndex(of: UInt8(ascii: "(")), let close = bytes.lastIndex(of: UInt8(ascii: ")")),
                  open < close else { return nil }
            let words = ProcReader.words(bytes[bytes.index(after: close)...])
            guard words.count > 19, let state = words[0].first, let flags = Int(Substring(words[6])),
                  let user = Int(Substring(words[11])), let system = Int(Substring(words[12])),
                  let start = Int(Substring(words[19])) else { return nil }
            name = String(text[bytes.index(after: open)..<close])
            self.state = Character(UnicodeScalar(state))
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
            for line in text.utf8.split(separator: UInt8(ascii: "\n")) {
                if line.starts(with: "Uid:".utf8) {
                    // real, effective, saved, file system
                    let words = ProcReader.words(line)
                    user = words.count > 2 ? UInt32(Substring(words[2])) : nil
                } else if line.starts(with: "VmRSS:".utf8) {
                    memory = Self.value(line)
                } else if line.starts(with: "VmSwap:".utf8) {
                    swap = Self.value(line)
                }
            }
        }

        private static func value(_ line: Substring.UTF8View) -> Int {
            ProcReader.words(line).dropFirst().first.flatMap { Int(Substring($0)) } ?? 0
        }
    }
}
