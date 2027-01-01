// What one program uses, read from /proc (Linux) or ps (FreeBSD).

import Foundation

/// The state of a process at one moment.
public struct ProcessSample: Equatable, Sendable {
    /// Kilobytes. PSS and private memory are 0 where the system does not say.
    public var rss = 0
    public var pss = 0
    public var privateMemory = 0
    public var threads = 0
    /// How often a thread went to sleep since the start: each is a wakeup.
    public var switches = 0
    public var cpuSeconds = 0.0

    public init() {}

    /// The sample of `pid`; nil when it does not run.
    public static func take(_ pid: Int32) -> ProcessSample? {
        #if os(Linux)
        guard let stat = text("/proc/\(pid)/stat"), let cpu = cpuTicks(stat: stat) else { return nil }
        var sample = ProcessSample()
        sample.cpuSeconds = Double(cpu) / Double(max(1, sysconf(Int32(_SC_CLK_TCK))))
        sample.readMemory(smaps: text("/proc/\(pid)/smaps_rollup") ?? "")
        for thread in (try? FileManager.default.contentsOfDirectory(atPath: "/proc/\(pid)/task")) ?? [] {
            sample.threads += 1
            sample.switches += field("voluntary_ctxt_switches", in: text("/proc/\(pid)/task/\(thread)/status") ?? "") ?? 0
        }
        return sample
        #else
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-o", "rss=", "-o", "nlwp=", "-o", "nvcsw=", "-o", "time=", "-p", String(pid)]
        process.standardOutput = output
        guard (try? process.run()) != nil else { return nil }
        let line = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return ProcessSample(ps: line)
        #endif
    }

    private static func text(_ path: String) -> String? {
        FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) }
    }

    /// "name: 123 kB" or "name:\t123".
    static func field(_ name: String, in text: String) -> Int? {
        for line in text.split(separator: "\n") where line.hasPrefix(name + ":") {
            return line.dropFirst(name.count + 1).split { $0 == " " || $0 == "\t" }.first.flatMap { Int($0) }
        }
        return nil
    }

    mutating func readMemory(smaps: String) {
        rss = Self.field("Rss", in: smaps) ?? 0
        pss = Self.field("Pss", in: smaps) ?? 0
        privateMemory = (Self.field("Private_Clean", in: smaps) ?? 0) + (Self.field("Private_Dirty", in: smaps) ?? 0)
    }

    /// utime + stime; the name before them may have spaces and brackets.
    static func cpuTicks(stat: String) -> Int? {
        guard let end = stat.lastIndex(of: ")") else { return nil }
        let words = stat[stat.index(after: end)...].split(separator: " ")
        guard words.count > 12, let user = Int(words[11]), let system = Int(words[12]) else { return nil }
        return user + system
    }

    /// "rss nlwp nvcsw [days-][hours:]minutes:seconds"
    init?(ps line: String) {
        let words = line.split(whereSeparator: \.isWhitespace)
        guard words.count >= 4, let rss = Int(words[0]), let threads = Int(words[1]), let switches = Int(words[2]) else { return nil }
        self.rss = rss
        self.threads = threads
        self.switches = switches
        cpuSeconds = words[3].split { $0 == ":" || $0 == "-" }.reduce(0) { $0 * 60 + (Double($1) ?? 0) }
    }
}
