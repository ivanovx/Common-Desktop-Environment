public struct VolumeStatus: Equatable, Sendable {
    public var percent: Int
    public var muted: Bool

    public init(percent: Int, muted: Bool) {
        self.percent = percent
        self.muted = muted
    }

    /// 0 muted or silent, 1...3 low to high.
    public var level: Int {
        guard !muted, percent > 0 else { return 0 }
        return percent < 34 ? 1 : percent < 67 ? 2 : 3
    }
}
