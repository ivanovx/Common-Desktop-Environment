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

    /// 0...4 bars.
    public var bars: Int {
        guard connected, let signal else { return 0 }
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

    public func wireless() -> WirelessStatus? {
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
        let switches = rfkill("bluetooth")
        guard !switches.isEmpty || !list("/sys/class/bluetooth").isEmpty else { return nil }
        let hard = switches.contains { $0.hard }
        return BluetoothStatus(enabled: !switches.contains { $0.soft || $0.hard }, hardBlocked: hard)
    }

    public func battery() -> BatteryStatus? {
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

/// The sound mixer: PulseAudio/PipeWire through `pactl`, else ALSA's `amixer`.
public enum VolumeControl {
    public enum Tool: Sendable { case pactl, amixer }

    public static func tool(path: String = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin") -> Tool? {
        if CommandFinder.find("pactl", path: path) != nil { return .pactl }
        if CommandFinder.find("amixer", path: path) != nil { return .amixer }
        return nil
    }

    /// The commands that read the volume; their output goes to `parse`.
    public static func readCommands(_ tool: Tool) -> [[String]] {
        switch tool {
        case .pactl: [["pactl", "get-sink-volume", "@DEFAULT_SINK@"], ["pactl", "get-sink-mute", "@DEFAULT_SINK@"]]
        case .amixer: [["amixer", "get", "Master"]]
        }
    }

    public static func parse(_ outputs: [String], tool: Tool) -> VolumeStatus? {
        let text = outputs.joined(separator: "\n")
        // The first "NN%" is the (front-left) volume.
        guard let range = text.range(of: #"\d+%"#, options: .regularExpression),
              let percent = Int(text[range].dropLast()) else { return nil }
        let muted = switch tool {
        case .pactl: text.contains("Mute: yes")
        case .amixer: text.contains("[off]")
        }
        return VolumeStatus(percent: min(150, percent), muted: muted)
    }

    public static func setCommand(_ tool: Tool, percent: Int) -> [String] {
        let percent = max(0, min(100, percent))
        return switch tool {
        case .pactl: ["pactl", "set-sink-volume", "@DEFAULT_SINK@", "\(percent)%"]
        case .amixer: ["amixer", "-q", "set", "Master", "\(percent)%"]
        }
    }

    public static func muteCommand(_ tool: Tool, muted: Bool) -> [String] {
        switch tool {
        case .pactl: ["pactl", "set-sink-mute", "@DEFAULT_SINK@", muted ? "1" : "0"]
        case .amixer: ["amixer", "-q", "set", "Master", muted ? "mute" : "unmute"]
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
