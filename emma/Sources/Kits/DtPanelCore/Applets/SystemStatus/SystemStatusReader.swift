import Foundation

public struct SystemStatusReader: Sendable {
    public var root: String

    /// `EDS_SYSFS_ROOT` puts a fake /sys and /proc under another directory
    /// (to try the applets on a machine without the hardware).
    public init(root: String = ProcessInfo.processInfo.environment["EDS_SYSFS_ROOT"] ?? "") { self.root = root }

    private func read(_ path: String) -> String? {
        (try? String(contentsOfFile: root + path, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func list(_ path: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: root + path)) ?? []).sorted()
    }

    private func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: root + path) }

    /// rfkill switches of `type` ("wlan", "bluetooth"): (soft, hard) blocked.
    private func rfkill(_ type: String) -> [(soft: Bool, hard: Bool)] {
        list("/sys/class/rfkill").compactMap { name in
            let base = "/sys/class/rfkill/\(name)"
            guard read(base + "/type") == type else { return nil }
            return (read(base + "/soft") == "1", read(base + "/hard") == "1")
        }
    }

    /// The kernel has no /sys: the BSDs answer through sysctl and the
    /// interface list instead.
    private var usesSysfs: Bool { !root.isEmpty || exists("/sys/class") }

    /// Wi-Fi is that of FreeBSD: see `BSDWireless`.
    public var hasBSDWireless: Bool { !usesSysfs && !BSDInterface.cards.isEmpty }

    public func wireless() -> WirelessStatus? {
        guard usesSysfs else { return bsdWireless() }
        guard let interface = list("/sys/class/net").first(where: {
            exists("/sys/class/net/\($0)/wireless") || exists("/sys/class/net/\($0)/phy80211")
        }) else { return nil }
        let switches = rfkill("wlan")
        let enabled = !switches.contains { $0.soft || $0.hard }
        let connected = enabled && read("/sys/class/net/\(interface)/operstate") == "up"
        var signal: Int?
        // "wlan0: 0000   54.  -56.  -256 ..." : link quality out of 70.
        for line in (read("/proc/net/wireless") ?? "").split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: " ", omittingEmptySubsequences: true)
            guard fields.count >= 3, fields[0] == "\(interface):",
                  let quality = Double(fields[2].trimmingCharacters(in: CharacterSet(charactersIn: "."))) else { continue }
            signal = max(0, min(100, Int((quality / 70 * 100).rounded())))
        }
        return WirelessStatus(interface: interface, enabled: enabled, connected: connected,
                              signal: connected ? signal : nil)
    }

    public func bluetooth() -> BluetoothStatus? {
        guard usesSysfs else { return nil }
        let switches = rfkill("bluetooth")
        guard !switches.isEmpty || !list("/sys/class/bluetooth").isEmpty else { return nil }
        let hard = switches.contains { $0.hard }
        return BluetoothStatus(enabled: !switches.contains { $0.soft || $0.hard }, hardBlocked: hard)
    }

    public func battery() -> BatteryStatus? {
        guard usesSysfs else { return bsdBattery() }
        for name in list("/sys/class/power_supply") {
            let base = "/sys/class/power_supply/\(name)"
            guard read(base + "/type") == "Battery", read(base + "/present") != "0",
                  let percent = read(base + "/capacity").flatMap({ Int($0) }) else { continue }
            let state: BatteryStatus.State = switch read(base + "/status")?.lowercased() {
            case "charging": .charging
            case "discharging", "not charging": .discharging
            case "full": .full
            default: .unknown
            }
            return BatteryStatus(percent: max(0, min(100, percent)), state: state)
        }
        return nil
    }
}

extension SystemStatusReader {
    /// A wlan interface (FreeBSD names them wlan0, wlan1, ...): up is on, and
    /// its link is up when it is associated with a network. IFF_RUNNING is
    /// set without a network too. A card without an interface is off.
    func bsdWireless() -> WirelessStatus? {
        guard !BSDInterface.cards.isEmpty else { return nil }
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        var result = WirelessStatus(interface: "", enabled: false, connected: false, signal: nil)
        defer { freeifaddrs(list) }
        var entry = list
        while let current = entry?.pointee {
            defer { entry = current.ifa_next }
            // The entry of the link itself has its if_data.
            guard let name = current.ifa_name.map({ String(cString: $0) }), name.hasPrefix("wlan"),
                  let family = current.ifa_addr?.pointee.sa_family, Int32(family) == BSDInterface.linkFamily,
                  let data = current.ifa_data else { continue }
            let up = Int32(bitPattern: current.ifa_flags) & Int32(IFF_UP) != 0
            let hasLink = data.load(fromByteOffset: BSDInterface.linkStateOffset, as: UInt8.self) == BSDInterface.linkIsUp
            result = WirelessStatus(interface: name, enabled: up, connected: up && hasLink, signal: nil)
            if result.connected { break }
        }
        return result
    }

    /// ACPI: hw.acpi.battery.life is the charge in percent, state 1 is
    /// discharging and 2 charging.
    func bsdBattery() -> BatteryStatus? {
        guard let units = Sysctl.integer("hw.acpi.battery.units"), units > 0,
              let life = Sysctl.integer("hw.acpi.battery.life"), life >= 0 else { return nil }
        let state = Sysctl.integer("hw.acpi.battery.state") ?? -1
        let value: BatteryStatus.State = state & 2 != 0 ? .charging : state & 1 != 0 ? .discharging
            : state == 0 && life >= 95 ? .full : .unknown
        return BatteryStatus(percent: max(0, min(100, life)), state: value)
    }
}
