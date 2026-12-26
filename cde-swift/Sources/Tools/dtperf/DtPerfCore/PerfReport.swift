// A measurement of the desktop and its comparison with an earlier one.

import Foundation

public struct ProgramUsage: Codable, Equatable, Sendable {
    public var name: String
    /// Megabytes.
    public var rss: Double
    public var pss: Double
    public var privateMemory: Double
    public var threads: Int
    public var wakeupsPerSecond: Double
    public var cpuPercent: Double

    public init(name: String, rss: Double, pss: Double, privateMemory: Double, threads: Int,
                wakeupsPerSecond: Double, cpuPercent: Double) {
        self.name = name
        self.rss = rss
        self.pss = pss
        self.privateMemory = privateMemory
        self.threads = threads
        self.wakeupsPerSecond = wakeupsPerSecond
        self.cpuPercent = cpuPercent
    }

    /// What happened between two samples `seconds` apart.
    public init(name: String, from start: ProcessSample, to end: ProcessSample, seconds: Double) {
        self.init(name: name, rss: Double(end.rss) / 1024, pss: Double(end.pss) / 1024,
                  privateMemory: Double(end.privateMemory) / 1024, threads: end.threads,
                  wakeupsPerSecond: Double(max(0, end.switches - start.switches)) / seconds,
                  cpuPercent: max(0, end.cpuSeconds - start.cpuSeconds) / seconds * 100)
    }
}

public struct PerfReport: Codable, Equatable, Sendable {
    public var programs: [ProgramUsage]

    public init(programs: [ProgramUsage]) { self.programs = programs }

    public var table: String {
        func row(_ name: String, _ cells: [String]) -> String {
            name.padding(toLength: 12, withPad: " ", startingAt: 0) + cells.map { String(repeating: " ", count: max(1, 9 - $0.count)) + $0 }.joined()
        }
        func number(_ value: Double) -> String { String(format: "%.1f", value) }
        var lines = [row("program", ["RSS MB", "PSS MB", "own MB", "threads", "wake/s", "CPU %"])]
        for usage in programs {
            lines.append(row(usage.name, [number(usage.rss), number(usage.pss), number(usage.privateMemory),
                                          String(usage.threads), number(usage.wakeupsPerSecond), number(usage.cpuPercent)]))
        }
        func total(_ key: KeyPath<ProgramUsage, Double>) -> String { number(programs.reduce(0) { $0 + $1[keyPath: key] }) }
        lines.append(row("total", [total(\.rss), total(\.pss), total(\.privateMemory),
                                   String(programs.reduce(0) { $0 + $1.threads }), total(\.wakeupsPerSecond), total(\.cpuPercent)]))
        return lines.joined(separator: "\n")
    }

    /// What got worse than in `base`, a line each. Small numbers move by
    /// themselves: a megabyte, half a wakeup and half a percent are free.
    public func regressions(from base: PerfReport, tolerance: Double) -> [String] {
        var result: [String] = []
        for old in base.programs {
            guard let now = programs.first(where: { $0.name == old.name }) else {
                result.append("\(old.name): does not run")
                continue
            }
            func compare(_ what: String, _ before: Double, _ after: Double, free: Double) {
                if after > before * (1 + tolerance / 100) + free {
                    result.append(String(format: "%@: %@ %.1f, was %.1f", old.name as NSString, what as NSString, after, before))
                }
            }
            // RSS counts the shared pages of the others too; where private
            // memory is known it is the one that says something.
            if old.privateMemory > 0, now.privateMemory > 0 {
                compare("own memory (MB)", old.privateMemory, now.privateMemory, free: 1)
            } else {
                compare("RSS (MB)", old.rss, now.rss, free: 2)
            }
            compare("wakeups a second", old.wakeupsPerSecond, now.wakeupsPerSecond, free: 0.5)
            compare("CPU (%)", old.cpuPercent, now.cpuPercent, free: 0.5)
        }
        return result
    }
}
