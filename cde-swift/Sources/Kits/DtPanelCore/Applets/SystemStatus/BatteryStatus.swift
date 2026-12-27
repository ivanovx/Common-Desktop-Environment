public struct BatteryStatus: Equatable, Sendable {
    public enum State: String, Sendable { case charging, discharging, full, unknown }
    public var percent: Int
    public var state: State

    public init(percent: Int, state: State) {
        self.percent = percent
        self.state = state
    }
}
