public struct UsedAmount: Equatable, Sendable {
    /// Bytes.
    public var used: Int, total: Int

    public init(used: Int, total: Int) {
        self.used = used
        self.total = total
    }

    public var percent: Double { total > 0 ? min(100, max(0, Double(used) / Double(total) * 100)) : 0 }
}
