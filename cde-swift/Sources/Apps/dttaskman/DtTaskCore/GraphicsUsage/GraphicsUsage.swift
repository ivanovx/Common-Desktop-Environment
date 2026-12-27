import DtPanelCore

public struct GraphicsUsage: Equatable, Sendable {
    public var name: String
    /// Percent of the time that the card works.
    public var percent: Double
    /// Its own memory; nil when it uses that of the computer.
    public var memory: UsedAmount?

    public init(name: String, percent: Double, memory: UsedAmount? = nil) {
        self.name = name
        self.percent = percent
        self.memory = memory
    }
}
