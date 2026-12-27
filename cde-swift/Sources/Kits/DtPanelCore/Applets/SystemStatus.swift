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

public struct BluetoothStatus: Equatable, Sendable {
    public var enabled: Bool
    /// Blocked by a hardware switch: it cannot be turned on from here.
    public var hardBlocked: Bool

    public init(enabled: Bool, hardBlocked: Bool) {
        self.enabled = enabled
        self.hardBlocked = hardBlocked
    }
}

public struct BatteryStatus: Equatable, Sendable {
    public enum State: String, Sendable { case charging, discharging, full, unknown }
    public var percent: Int
    public var state: State

    public init(percent: Int, state: State) {
        self.percent = percent
        self.state = state
    }
}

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

public struct SystemStatusReader: Sendable {
    public var root: String

    /// `CDE_SYSFS_ROOT` puts a fake /sys and /proc under another directory
    /// (to try the applets on a machine without the hardware).
    public init(root: String = ProcessInfo.processInfo.environment["CDE_SYSFS_ROOT"] ?? "") { self.root = root }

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

public enum BSDInterface {
    /// The Wi-Fi cards ("iwm0"), whether they have an interface or not.
    public static var cards: [String] {
        (Sysctl.string("net.wlan.devices") ?? "").split(separator: " ").map(String.init)
    }

    /// AF_LINK, ifi_link_state in struct if_data, and LINK_STATE_UP.
    static let linkFamily: Int32 = 18, linkStateOffset = 4, linkIsUp: UInt8 = 2
}

/// sysctl(3) by name, found at run time: the same code builds where the
/// C library has no sysctl (Linux) and answers nil there.
public enum Sysctl {
    private typealias Function = @convention(c) (UnsafePointer<CChar>, UnsafeMutableRawPointer?,
                                                 UnsafeMutablePointer<Int>, UnsafeRawPointer?, Int) -> Int32
    nonisolated(unsafe) private static let function: Function? = dlsym(dlopen(nil, RTLD_LAZY), "sysctlbyname")
        .map { unsafeBitCast($0, to: Function.self) }

    public static func data(_ name: String) -> [UInt8]? {
        guard let function else { return nil }
        var size = 0
        guard function(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard bytes.withUnsafeMutableBytes({ function(name, $0.baseAddress, &size, nil, 0) }) == 0 else { return nil }
        return Array(bytes.prefix(size))
    }

    public static func string(_ name: String) -> String? {
        data(name).map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// An int, long or quad value.
    public static func integer(_ name: String) -> Int? {
        guard let bytes = data(name) else { return nil }
        switch bytes.count {
        case 4: return Int(bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        case 8: return Int(bytes.withUnsafeBytes { $0.loadUnaligned(as: Int64.self) })
        default: return nil
        }
    }
}

/// The sound mixer: PulseAudio/PipeWire through `pactl`, else ALSA's
/// `amixer`, else FreeBSD's `mixer`.
public enum VolumeControl {
    public enum Tool: Sendable { case pactl, amixer, mixer }

    public static func tool(path: String = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin") -> Tool? {
        if CommandFinder.find("pactl", path: path) != nil { return .pactl }
        if CommandFinder.find("amixer", path: path) != nil { return .amixer }
        #if !os(Linux)
        if CommandFinder.find("mixer", path: path) != nil { return .mixer }
        #endif
        return nil
    }

    /// The commands that read the volume; their output goes to `parse`.
    public static func readCommands(_ tool: Tool) -> [[String]] {
        switch tool {
        case .pactl: [["pactl", "get-sink-volume", "@DEFAULT_SINK@"], ["pactl", "get-sink-mute", "@DEFAULT_SINK@"]]
        case .amixer: [["amixer", "get", "Master"]]
        case .mixer: [["mixer", "vol.volume"], ["mixer", "vol.mute"]]
        }
    }

    public static func parse(_ outputs: [String], tool: Tool) -> VolumeStatus? {
        let text = outputs.joined(separator: "\n")
        if tool == .mixer {
            // "vol.volume=0.75:0.75" and "vol.mute=0" (mixer(8) of FreeBSD 14 and later).
            guard let range = text.firstRange(of: #/vol\.volume=[0-9.]+/#),
                  let level = Double(text[range].dropFirst("vol.volume=".count)) else { return nil }
            return VolumeStatus(percent: min(150, Int((level * 100).rounded())), muted: text.contains("vol.mute=1"))
        }
        // The first "NN%" is the (front-left) volume.
        guard let range = text.firstRange(of: #/\d+%/#),
              let percent = Int(text[range].dropLast()) else { return nil }
        let muted = switch tool {
        case .pactl: text.contains("Mute: yes")
        case .amixer: text.contains("[off]")
        case .mixer: false
        }
        return VolumeStatus(percent: min(150, percent), muted: muted)
    }

    public static func setCommand(_ tool: Tool, percent: Int) -> [String] {
        let percent = max(0, min(100, percent))
        return switch tool {
        case .pactl: ["pactl", "set-sink-volume", "@DEFAULT_SINK@", "\(percent)%"]
        case .amixer: ["amixer", "-q", "set", "Master", "\(percent)%"]
        case .mixer: ["mixer", "vol.volume=" + String(format: "%.2f", Double(percent) / 100)]
        }
    }

    public static func muteCommand(_ tool: Tool, muted: Bool) -> [String] {
        switch tool {
        case .pactl: ["pactl", "set-sink-mute", "@DEFAULT_SINK@", muted ? "1" : "0"]
        case .amixer: ["amixer", "-q", "set", "Master", muted ? "mute" : "unmute"]
        case .mixer: ["mixer", "vol.mute=" + (muted ? "1" : "0")]
        }
    }
}

public enum CommandFinder {
    /// The full path of `name` on `path`, nil when it is not installed.
    public static func find(_ name: String, path: String = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin") -> String? {
        func runnable(_ file: String) -> Bool {
            var info = stat()
            return access(file, X_OK) == 0 && stat(file, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
        }
        if name.hasPrefix("/") { return runnable(name) ? name : nil }
        let directories = path.components(separatedBy: ":") + ["/usr/sbin", "/sbin", "/usr/local/bin"]
        for directory in directories where !directory.isEmpty {
            let candidate = directory + "/" + name
            if runnable(candidate) { return candidate }
        }
        return nil
    }

    /// The first of `commands` whose program is installed.
    public static func first(_ commands: [[String]]) -> [String]? {
        commands.first { $0.first.flatMap { find($0) } != nil }
    }
}
