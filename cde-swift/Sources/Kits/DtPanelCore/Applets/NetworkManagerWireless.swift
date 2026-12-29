/// Wi-Fi through NetworkManager's nmcli.
public struct NetworkManagerWireless: Equatable, Sendable {
    /// The network in use.
    public var network: String?
    /// Those in reach, the strongest first.
    public var networks: [WirelessNetwork] = []

    public static let listCommand = ["nmcli", "-t", "-f", "ACTIVE,SIGNAL,SECURITY,SSID", "dev", "wifi", "list"]

    /// "yes:72:WPA2:Home\\: 5 GHz"; the access points of a network are one.
    public init(output: String) {
        var found: [String: WirelessNetwork] = [:]
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = Self.fields(line)
            guard fields.count == 4, let signal = Int(fields[1]), !fields[3].isEmpty else { continue }
            let name = fields[3]
            if fields[0] == "yes" { network = name }
            if (found[name]?.signal ?? -1) < signal {
                found[name] = WirelessNetwork(name: name, signal: signal, isSecured: !fields[2].isEmpty && fields[2] != "--")
            }
        }
        networks = found.values.sorted { ($1.signal, $0.name) < ($0.signal, $1.name) }
    }

    /// Split at the colons without a backslash before them.
    static func fields(_ line: Substring) -> [String] {
        var fields = [""], isEscaped = false
        for character in line {
            if isEscaped {
                fields[fields.count - 1].append(character)
                isEscaped = false
            } else if character == "\\" {
                isEscaped = true
            } else if character == ":" {
                fields.append("")
            } else {
                fields[fields.count - 1].append(character)
            }
        }
        return fields
    }

    /// For a terminal: it asks for the password when none is saved.
    public static func connectCommand(_ network: WirelessNetwork) -> [String] {
        ["nmcli", "--ask", "device", "wifi", "connect", network.name]
    }
}
