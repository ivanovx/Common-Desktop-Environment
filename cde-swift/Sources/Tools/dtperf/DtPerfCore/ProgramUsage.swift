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
