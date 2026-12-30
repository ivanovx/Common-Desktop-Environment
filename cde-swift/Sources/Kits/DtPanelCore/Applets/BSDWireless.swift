import Foundation

public struct BSDWireless: Equatable, Sendable {
    /// The network in use.
    public var network: String?
    public var signal: Int?
    /// Those in reach, the strongest first.
    public var networks: [WirelessNetwork] = []
    /// The numbers that wpa_supplicant gave to the networks it knows. Empty
    /// when this user may not talk to it.
    public var known: [String: Int] = [:]

    private static let separator = "--cde--"

    /// Reads everything; the output goes to `init(output:)`.
    public static func readCommand(_ interface: String) -> [String] {
        command(interface, state + ["/sbin/ifconfig -v \"$1\" list scan", "/usr/sbin/wpa_cli -i \"$1\" list_networks"])
    }

    /// Reads only the name and the signal of the network in use, for the
    /// panel, which asks every few seconds.
    public static func stateCommand(_ interface: String) -> [String] { command(interface, state) }

    private static let state = ["/sbin/ifconfig \"$1\"", "/sbin/ifconfig \"$1\" list sta"]

    private static func command(_ interface: String, _ parts: [String]) -> [String] {
        let script = parts.joined(separator: "; echo; echo \(separator); ")
        return ["/bin/sh", "-c", script, "sh", interface]
    }

    public init(output: String) {
        let parts = output.components(separatedBy: Self.separator)
        func part(_ index: Int) -> String { index < parts.count ? parts[index] : "" }
        network = WirelessStatus.networkName(ifconfig: part(0)).map(Self.name(shown:))
        networks = Self.networks(scan: part(2))
        signal = Self.signal(stations: part(1)) ?? networks.first { $0.name == network }?.signal
        known = Self.known(wpa: part(3))
    }

    /// Percent of `decibels` above the noise; 40 is as good as it gets.
    static func percent(_ decibels: Double) -> Int { Int(max(0, min(100, decibels * 2.5)).rounded()) }

    /// "ADDR AID CHAN RATE RSSI IDLE ...", then a line for the access point:
    /// "00:11:22:33:44:55 1 6 54M 33.5 0 ...". RSSI is above the noise here.
    static func signal(stations: String) -> Int? {
        for line in stations.split(whereSeparator: \.isNewline) {
            let words = line.split(whereSeparator: \.isWhitespace)
            guard words.count > 4, isAddress(words[0]), let value = Double(words[4]) else { continue }
            return percent(value)
        }
        return nil
    }

    /// "Home Net   00:11:22:33:44:55    6   54M  -62:-95   100 EPS  RSN ..."
    static func networks(scan: String) -> [WirelessNetwork] {
        var found: [String: WirelessNetwork] = [:]
        for line in scan.split(whereSeparator: \.isNewline) {
            // Without a regular expression: this runs every few seconds.
            let words = line.split(whereSeparator: \.isWhitespace)
            guard let address = words.firstIndex(where: isAddress), words.count > address + 4 else { continue }
            let levels = words[address + 3].split(separator: ":")
            guard levels.count == 2, let strength = Double(levels[0]), let noise = Double(levels[1]) else { continue }
            let name = name(shown: line[..<words[address].startIndex].trimmingCharacters(in: .whitespaces))
            // A hidden network has no name to choose it by.
            guard !name.isEmpty else { continue }
            let details = words[(address + 5)...]
            let hasKeys = details.contains { $0.contains("RSN") || $0.contains("WPA") }
            let isPrivate = details.first?.contains("P") ?? false
            // WEP protects nothing and wpa_supplicant has left it.
            guard hasKeys || !isPrivate else { continue }
            let network = WirelessNetwork(name: name, signal: percent(strength - noise), isSecured: hasKeys)
            if (found[name]?.signal ?? -1) < network.signal { found[name] = network }
        }
        return found.values.sorted { ($1.signal, $0.name) < ($0.signal, $1.name) }
    }

    /// "0\tHome Net\tany\t[CURRENT]"
    static func known(wpa: String) -> [String: Int] {
        var result: [String: Int] = [:]
        for line in wpa.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count >= 3, let number = Int(fields[0]) else { continue }
            result[unescaped(String(fields[1]))] = number
        }
        return result
    }

    private static func isAddress(_ text: Substring) -> Bool {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        return parts.count == 6 && parts.allSatisfy { $0.count == 2 && $0.allSatisfy { $0.isASCII && $0.isHexDigit } }
    }

    /// ifconfig shows a name with anything but ASCII as "0x" and its bytes.
    static func name(shown text: String) -> String {
        guard text.hasPrefix("0x"), text.utf8.count > 2, text.utf8.count % 2 == 0 else { return text }
        var bytes: [UInt8] = []
        var rest = text.dropFirst(2)
        while !rest.isEmpty {
            guard let byte = UInt8(rest.prefix(2), radix: 16) else { return text }
            bytes.append(byte)
            rest = rest.dropFirst(2)
        }
        return String(validating: bytes, as: UTF8.self) ?? text
    }

    /// wpa_cli writes such bytes as "\xd0".
    static func unescaped(_ text: String) -> String {
        var bytes: [UInt8] = []
        var rest = Array(text.utf8)[...]
        while let byte = rest.popFirst() {
            guard byte == UInt8(ascii: "\\"), let next = rest.popFirst() else { bytes.append(byte); continue }
            if next == UInt8(ascii: "x"), let value = UInt8(String(decoding: rest.prefix(2), as: UTF8.self), radix: 16) {
                bytes.append(value)
                rest = rest.dropFirst(2)
            } else {
                bytes.append(next)
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    // MARK: changes

    /// The command that connects to a network which wpa_supplicant knows and
    /// gets the address and the gateway there. All of it is the work of root,
    /// even where this user may talk to wpa_supplicant.
    public static func switchCommand(_ interface: String, number: Int) -> [String] {
        RootCommand.argv(["/bin/sh", "-c", switchScript, "sh", interface, String(number)])
    }

    /// $1 interface, $2 the number of the network.
    static let switchScript = (BSDNetworkRenewal.forget + [
        #"/usr/sbin/wpa_cli -i "$1" select_network "$2" >/dev/null"#,
    ] + BSDNetworkRenewal.obtain(isNew: #"echo "$s" | grep -qx "id=$2""#) + [
        // Choosing one turned the others off, also for later.
        #"/usr/sbin/wpa_cli -i "$1" enable_network all >/dev/null"#,
        #"echo "Press Return to close.""#,
        "read -r answer",
    ]).joined(separator: "; ")

    /// Turns the interface on or off.
    public static func enableCommand(_ interface: String, _ enabled: Bool) -> [String] {
        RootCommand.argv(["/sbin/ifconfig", interface, enabled ? "up" : "down"])
    }

    /// Makes the interface of the card `device` and starts it at every boot.
    public static func setUpCommand(device: String, interface: String = "wlan0") -> [String] {
        RootCommand.argv(["/bin/sh", "-c", """
            /usr/sbin/sysrc "wlans_$1=$2" "ifconfig_$2=WPA SYNCDHCP"; \
            [ -e /etc/wpa_supplicant.conf ] || (umask 077; echo "ctrl_interface=/var/run/wpa_supplicant" > /etc/wpa_supplicant.conf); \
            /sbin/ifconfig "$2" create wlandev "$1" && /usr/sbin/service netif start "$2"; \
            echo "Press Return to close."; read -r answer
            """, "sh", device, interface])
    }

    /// Asks for the password of the network, saves both in
    /// wpa_supplicant.conf and connects.
    public static func joinCommand(_ interface: String, network: WirelessNetwork) -> [String] {
        // The name comes from the radio, from anyone: only its bytes in hex
        // reach the shell and the file.
        let name = network.name.utf8.map { String(format: "%02x", $0) }.joined()
        return RootCommand.argv(["/bin/sh", "-c", joinScript, "sh", interface, name, network.isSecured ? "1" : "0", "/etc/wpa_supplicant.conf"])
    }

    /// $1 interface, $2 name in hex, $3 whether it wants a password, $4 the
    /// file. One line and without "!": the shell of root may be csh.
    static let joinScript = [
        "umask 077",
        "key=",
        #"if [ "$3" = 1 ]; then printf "Password of the wireless network: "; stty -echo 2>/dev/null; IFS= read -r key; stty echo 2>/dev/null; echo"#,
        #"if [ ${#key} -lt 8 ] || [ ${#key} -gt 63 ]; then echo "It must have 8 to 63 characters. Press Return to close."; read -r answer; exit 1; fi; fi"#,
        #"[ -e "$4" ] || echo "ctrl_interface=/var/run/wpa_supplicant" > "$4""#,
        // The one chosen last wins over the others.
        #"top=$(sed -n "s/^[[:space:]]*priority=\([0-9][0-9]*\).*/\1/p" "$4" | sort -n | tail -1)"#,
        #"new=$(mktemp "$4.XXXXXX") || exit 1"#,
        // Without the entry that this script wrote for it before.
        #"awk -v s="ssid=$2" '/^[ \t]*network=[{]/ {b=""; i=1; d=0} i {b=b $0 "\n"; t=$0; gsub(/[ \t]/, "", t); if (t==s) d=1; if (t=="}") {if (d==0) printf "%s", b; i=0} next} {print} END {if (i) printf "%s", b}' "$4" > "$new" || exit 1"#,
        #"printf "network={\n\tssid=%s\n\tpriority=%s\n" "$2" $((${top:-0} + 1)) >> "$new""#,
        #"if [ "$3" = 1 ]; then printf "\tpsk=\"%s\"\n}\n" "$key" >> "$new"; else printf "\tkey_mgmt=NONE\n}\n" >> "$new"; fi"#,
        #"mv "$new" "$4" || exit 1"#,
        #"if [ -x /usr/sbin/service ]; then "# + (BSDNetworkRenewal.forget + [#"/usr/sbin/service netif restart "$1""#]
            + BSDNetworkRenewal.obtain()).joined(separator: "; ") + "; fi",
        #"echo "Press Return to close.""#,
        "read -r answer",
    ].joined(separator: "; ")
}
