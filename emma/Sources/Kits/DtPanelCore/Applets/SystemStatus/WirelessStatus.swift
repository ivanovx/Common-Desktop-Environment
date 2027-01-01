import Foundation

// What the panel applets show, read from /sys and /proc (cheap, no
// process) or, for sound, from the mixer's command-line tool. `root` lets
// the tests use a fake tree.

public struct WirelessStatus: Equatable, Sendable {
    public var interface: String
    /// The radio is on (not blocked by rfkill).
    public var enabled: Bool
    public var connected: Bool
    /// 0...100, when connected.
    public var signal: Int?

    public init(interface: String, enabled: Bool, connected: Bool, signal: Int?) {
        self.interface = interface
        self.enabled = enabled
        self.connected = connected
        self.signal = signal
    }

    /// 0...4 bars; all of them when connected with a signal that the system
    /// does not tell (the BSDs, Linux without wireless extensions).
    public var bars: Int {
        guard connected else { return 0 }
        guard let signal else { return 4 }
        return signal >= 75 ? 4 : signal >= 50 ? 3 : signal >= 25 ? 2 : 1
    }
}

// MARK: the BSDs

extension WirelessStatus {
    /// The network in `ifconfig wlan0` output: "\tssid HomeNet channel 6 ...".
    public static func networkName(ifconfig output: String) -> String? {
        for line in output.split(whereSeparator: \.isNewline) {
            let words = line.split(whereSeparator: \.isWhitespace)
            guard let index = words.firstIndex(of: "ssid"), index + 1 < words.count else { continue }
            let end = words[(index + 1)...].firstIndex(of: "channel") ?? words.endIndex
            let name = words[(index + 1)..<end].joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            return name.isEmpty || name == "\"\"" ? nil : name
        }
        return nil
    }
}
