import Foundation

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
