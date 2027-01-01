// Wi-Fi on FreeBSD: the state comes from ifconfig(8) and wpa_cli(8). Changing
// it is the work of root, so those commands run in a terminal, where sudo,
// doas or su ask for the password.

public struct WirelessNetwork: Equatable, Sendable {
    public var name: String
    /// 0...100
    public var signal: Int
    public var isSecured: Bool

    public init(name: String, signal: Int, isSecured: Bool) {
        self.name = name
        self.signal = signal
        self.isSecured = isSecured
    }
}
