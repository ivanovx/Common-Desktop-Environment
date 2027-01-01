import DtSvcCore
import Foundation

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
