import DtPanelCore
import Foundation

public struct TaskSample: Sendable {
    public var processes: [ProcessEntry] = []
    public var usage = SystemUsage()
}

/// Reads the processes and the usage of the system. The percents are of the
/// time since the last sample. One thread at a time may use it.
public final class TaskSampler: @unchecked Sendable {
    #if os(Linux)
    private let reader: ProcReader
    #endif
    private let files: SystemFiles
    private var graphics: GraphicsReader
    private var processors: ProcessorTimes?
    private var last: (time: Double, processes: [ProcessIdentity: ProcessEntry])?
    private let processorCount = Double(max(1, ProcessInfo.processInfo.activeProcessorCount))

    public init() {
        files = SystemFiles()
        #if os(Linux)
        reader = ProcReader(files: files)
        #endif
        graphics = GraphicsReader(files: files)
    }

    public func sample() -> TaskSample {
        let time = ProcessInfo.processInfo.systemUptime
        var sample = TaskSample()
        sample.usage = usage(time: time)
        sample.processes = processes()
        if let last { Self.setUsage(&sample.processes, since: last.processes, seconds: (time - last.time) * processorCount) }
        last = (time, Dictionary(sample.processes.map { ($0.identity, $0) }) { $1 })
        return sample
    }

    /// `seconds` of processor time were there for all processes together.
    static func setUsage(_ entries: inout [ProcessEntry], since old: [ProcessIdentity: ProcessEntry], seconds: Double) {
        guard seconds > 0 else { return }
        for index in entries.indices {
            guard let before = old[entries[index].identity] else { continue }
            entries[index].cpu = min(100, max(0, entries[index].cpuTime - before.cpuTime) / seconds * 100)
        }
    }

    private func processes() -> [ProcessEntry] {
        #if os(Linux)
        let known = last?.processes ?? [:]
        return reader.pids.compactMap { reader.entry($0, known: known) }
        #else
        return PSReader().entries()
        #endif
    }

    private func usage(time: Double) -> SystemUsage {
        var usage = SystemUsage()
        #if os(Linux)
        let now = files.text("/proc/stat").flatMap { ProcessorTimes(stat: $0) }
        let memory = MemoryUsage.linux(files.text("/proc/meminfo") ?? "")
        #else
        let now = Sysctl.data("kern.cp_time").flatMap { ProcessorTimes(bsd: $0) }
        let memory = MemoryUsage.bsd()
        #endif
        if let now, let processors { usage.cpu = now.usage(since: processors) }
        processors = now
        (usage.memory, usage.swap) = (memory.memory, memory.swap)
        usage.graphics = graphics.read(time: time)
        return usage
    }

    /// Whether the very same process still runs.
    public static func isRunning(_ identity: ProcessIdentity) -> Bool {
        #if os(Linux)
        ProcReader().identity(identity.pid) == identity
        #else
        PSReader().identity(identity.pid) == identity
        #endif
    }
}
