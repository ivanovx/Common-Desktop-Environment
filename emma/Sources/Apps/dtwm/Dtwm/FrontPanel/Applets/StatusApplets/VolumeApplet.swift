import EDSGeometry
import DtPanelCore
import Foundation
import MotifControls
import MotifGraphics

final class VolumeApplet: PanelApplet {
    let id = "volume"
    let title = "Sound"
    let refreshInterval: TimeInterval? = 30

    private let host: AppletHost
    private let tool = VolumeControl.tool()
    private var status: VolumeStatus?
    private var reading = false
    /// The mixer changed while it was read: the answer is old.
    private var isOutdated = false
    /// A command changes the mixer. What is asked for meanwhile waits here:
    /// a turn of the wheel is many steps, and only the last one counts.
    private var isSetting = false
    private var wantedPercent: Int?
    private var wantedMuted: Bool?

    init(host: AppletHost) {
        self.host = host
        _ = refresh()
    }

    var isAvailable: Bool { tool != nil }
    private var showsPercent: Bool { host.settings.bool("volume.percent", default: false) }

    /// The mixer is read in the background; the panel repaints when it answers.
    func refresh() -> Bool {
        guard let tool, !reading, !isSetting else { return false }
        reading = true
        let commands = VolumeControl.readCommands(tool)
        var outputs: [String] = []
        func next(_ index: Int) {
            guard index < commands.count else {
                reading = false
                if isOutdated {
                    isOutdated = false
                    _ = refresh()
                    return
                }
                let new = VolumeControl.parse(outputs, tool: tool)
                if new != status {
                    status = new
                    host.changed()
                }
                return
            }
            host.execute(commands[index]) { output in
                outputs.append(output)
                next(index + 1)
            }
        }
        next(0)
        return false
    }

    private var caption: String? {
        guard showsPercent, let status else { return nil }
        return status.muted ? "Mute" : "\(status.percent)%"
    }

    func width(_ context: OpaquePointer) -> Int { statusWidth(context, caption: caption) }

    func draw(_ context: OpaquePointer, _ rect: PixelRect) {
        let status = status
        drawStatus(context, rect, caption: caption) { x, y, size in
            PanelGlyphs.speaker(context, x: x, y: y, size: size, level: status?.level ?? 0,
                                muted: status?.muted ?? false)
        }
    }

    /// Sends the next wanted change, one at a time, then reads the mixer.
    private func applyWanted() {
        guard let tool, !isSetting else { return }
        let command: [String]
        if let percent = wantedPercent {
            wantedPercent = nil
            command = VolumeControl.setCommand(tool, percent: percent)
        } else if let muted = wantedMuted {
            wantedMuted = nil
            command = VolumeControl.muteCommand(tool, muted: muted)
        } else {
            _ = refresh()
            return
        }
        isSetting = true
        isOutdated = reading
        host.execute(command) { [weak self] _ in
            self?.isSetting = false
            self?.applyWanted()
        }
    }

    private func setMuted(_ muted: Bool) {
        guard tool != nil else { return }
        status?.muted = muted
        host.changed()
        wantedMuted = muted
        applyWanted()
    }

    private func setVolume(_ percent: Int) {
        guard tool != nil else { return }
        let percent = max(0, min(100, percent))
        status = VolumeStatus(percent: percent, muted: status?.muted ?? false)
        host.changed()
        wantedPercent = percent
        applyWanted()
    }

    func activate() { setMuted(!(status?.muted ?? false)) }

    func scroll(up: Bool) -> Bool {
        setVolume((status?.percent ?? 50) + (up ? 5 : -5))
        return true
    }

    private func openMixer() {
        host.open([(["pavucontrol"], false), (["pavucontrol-qt"], false), (["alsamixer"], true)], what: "sound mixer")
    }

    func menu() -> [AppletMenuItem] {
        let current = status?.percent ?? -1
        let steps = stride(from: 0, through: 100, by: 10).map { percent in
            AppletMenuItem("\(percent)%", checked: abs(current - percent) < 5) { [unowned self] in setVolume(percent) }
        }
        return [
            .info(status.map { "Volume \($0.percent)%" + ($0.muted ? ", muted" : "") } ?? "Volume unknown"),
            AppletMenuItem("Mute", checked: status?.muted ?? false) { [unowned self] in activate() },
            AppletMenuItem("Volume", children: steps),
            .separator,
            AppletMenuItem("Show percentage", checked: showsPercent) { [unowned self] in
                host.settings.set("volume.percent", !showsPercent)
                host.changed()
            },
            AppletMenuItem("Sound mixer…") { [unowned self] in openMixer() },
        ]
    }
}
