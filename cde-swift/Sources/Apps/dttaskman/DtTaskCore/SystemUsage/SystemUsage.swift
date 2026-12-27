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
