import DtPanelCore
import DtSvcCore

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
