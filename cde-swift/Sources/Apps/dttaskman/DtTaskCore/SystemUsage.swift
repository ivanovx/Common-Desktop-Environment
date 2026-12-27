import DtPanelCore
import DtSvcCore
import Foundation

public struct UsedAmount: Equatable, Sendable {
    /// Bytes.
    public var used: Int, total: Int

    public init(used: Int, total: Int) {
        self.used = used
        self.total = total
    }

    public var percent: Double { total > 0 ? min(100, max(0, Double(used) / Double(total) * 100)) : 0 }
}

/// What the whole computer uses now.
public struct SystemUsage: Equatable, Sendable {
    /// Percent of all processors; nil in the first sample.
    public var cpu: Double?
    public var memory: UsedAmount?
    /// The total is 0 when the system has no swap.
    public var swap: UsedAmount?
    /// Empty when no driver tells how busy its card is.
    public var graphics: [GraphicsUsage] = []

    public init() {}
}

/// Time of all processors since the start, in ticks.
struct ProcessorTimes: Equatable {
    var busy: Int, total: Int

    /// Percent between two readings.
    func usage(since old: ProcessorTimes) -> Double? {
        guard total > old.total else { return nil }
        return min(100, max(0, Double(busy - old.busy) / Double(total - old.total) * 100))
    }

    init(busy: Int, total: Int) {
        self.busy = busy
        self.total = total
    }

    /// "cpu user nice system idle iowait irq softirq steal ...". The guests
    /// after them are in "user" already.
    init?(stat: String) {
        guard let line = stat.split(separator: "\n").first, line.hasPrefix("cpu ") else { return nil }
        let ticks = line.split(separator: " ").dropFirst().prefix(8).compactMap { Int($0) }
        guard ticks.count >= 4 else { return nil }
        total = ticks.reduce(0, +)
        busy = total - ticks[3] - (ticks.count > 4 ? ticks[4] : 0)
    }

    /// kern.cp_time: user, nice, system, interrupt, idle.
    init?(bsd bytes: [UInt8]) {
        guard bytes.count >= 40 else { return nil }
        let ticks = bytes.withUnsafeBytes { buffer in (0..<5).map { buffer.loadUnaligned(fromByteOffset: $0 * 8, as: Int.self) } }
        total = ticks.reduce(0, +)
        busy = total - ticks[4]
    }
}

struct MemoryUsage: Equatable {
    var memory: UsedAmount?, swap: UsedAmount?

    static func linux(_ meminfo: String) -> MemoryUsage {
        var values: [Substring: Int] = [:]
        for line in meminfo.split(separator: "\n") {
            let words = line.split(whereSeparator: { $0 == " " || $0 == ":" })
            if words.count > 1, let value = Int(words[1]) { values[words[0]] = value * 1024 }
        }
        func amount(_ total: Substring, free: Substring) -> UsedAmount? {
            guard let total = values[total], let free = values[free] else { return nil }
            return UsedAmount(used: max(0, total - free), total: total)
        }
        // Available: with the caches that the kernel gives back when asked.
        return MemoryUsage(memory: amount("MemTotal", free: "MemAvailable"), swap: amount("SwapTotal", free: "SwapFree"))
    }

    static func bsd() -> MemoryUsage {
        var result = MemoryUsage()
        if let total = Sysctl.integer("hw.physmem"), let page = Sysctl.integer("hw.pagesize") {
            let free = ["free", "inactive", "laundry", "cache"].reduce(0) { $0 + (Sysctl.integer("vm.stats.vm.v_\($1)_count") ?? 0) }
            let cache = reclaimable(arc: Sysctl.integer("kstat.zfs.misc.arcstats.size"),
                                    minimum: Sysctl.integer("kstat.zfs.misc.arcstats.c_min"))
            result.memory = UsedAmount(used: max(0, total - free * page - cache), total: total)
        }
        if let output = ShortCommand.run("/usr/sbin/swapinfo", ["-k"], capture: true, quietErrors: true)?.text {
            result.swap = swap(swapinfo: output)
        }
        return result
    }

    /// The kernel counts the cache of ZFS as memory that is in use, but it
    /// gives back all above the minimum when programs need it.
    static func reclaimable(arc size: Int?, minimum: Int?) -> Int { max(0, (size ?? 0) - (minimum ?? 0)) }

    /// "/dev/ada0p2  4194304  1024  4193280  0%", a line for each device.
    static func swap(swapinfo: String) -> UsedAmount {
        var amount = UsedAmount(used: 0, total: 0)
        for line in swapinfo.split(whereSeparator: \.isNewline) where !line.hasPrefix("Total") {
            let words = line.split(whereSeparator: \.isWhitespace)
            guard words.count >= 4, let total = Int(words[1]), let used = Int(words[2]) else { continue }
            amount.total += total * 1024
            amount.used += used * 1024
        }
        return amount
    }
}
