public enum BSDInterface {
    /// The Wi-Fi cards ("iwm0"), whether they have an interface or not.
    public static var cards: [String] {
        (Sysctl.string("net.wlan.devices") ?? "").split(separator: " ").map(String.init)
    }

    /// AF_LINK, ifi_link_state in struct if_data, and LINK_STATE_UP.
    static let linkFamily: Int32 = 18, linkStateOffset = 4, linkIsUp: UInt8 = 2
}
