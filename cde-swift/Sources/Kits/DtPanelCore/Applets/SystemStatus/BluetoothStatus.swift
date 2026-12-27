public struct BluetoothStatus: Equatable, Sendable {
    public var enabled: Bool
    /// Blocked by a hardware switch: it cannot be turned on from here.
    public var hardBlocked: Bool

    public init(enabled: Bool, hardBlocked: Bool) {
        self.enabled = enabled
        self.hardBlocked = hardBlocked
    }
}
