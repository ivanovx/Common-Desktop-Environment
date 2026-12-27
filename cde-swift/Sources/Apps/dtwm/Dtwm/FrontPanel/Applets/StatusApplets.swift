import DtPanelCore
import Foundation
import MotifControls
import MotifGraphics

/// Glyph, then an optional caption: the common shape of the status applets.
private func statusWidth(_ context: OpaquePointer, caption: String?) -> Int {
    guard let caption, !caption.isEmpty else { return 30 }
    return 32 + Int(PanelControls.appletTextWidth(context, caption).rounded(.up)) + 5
}

private func drawStatus(_ context: OpaquePointer, _ rect: PixelRect, caption: String?,
                        glyph: (_ x: Double, _ y: Double, _ size: Double) -> Void) {
    PanelControls.appletCell(context, rect)
    glyph(Double(rect.x) + 15, Double(rect.y) + Double(rect.height) / 2, 20)
    if let caption, !caption.isEmpty {
        PanelControls.appletText(context, caption, x: Double(rect.x) + 30, rect: rect)
    }
}

// MARK: - Wi-Fi

final class WirelessApplet: PanelApplet {
    let id = "wifi"
    let title = "Wi-Fi"
    let refreshInterval: TimeInterval? = 10

    private let host: AppletHost
    private let reader: SystemStatusReader
    private var status: WirelessStatus?
    private var network: String?
    /// FreeBSD only: what its commands told last.
    private var details: BSDWireless?
    private var isReading = false

    init(host: AppletHost, reader: SystemStatusReader = SystemStatusReader()) {
        self.host = host
        self.reader = reader
        _ = refresh()
    }

    var isAvailable: Bool { status != nil }
    private var showsName: Bool { host.settings.bool("wifi.name", default: false) }
    private var showsSignal: Bool { host.settings.bool("wifi.signal", default: false) }

    func refresh() -> Bool {
        var new = reader.wireless()
        if reader.hasBSDWireless {
            // Its commands tell the signal; until they answer the last one stays.
            if new?.connected == true { new?.signal = status?.signal } else { network = nil }
            defer { status = new }
            if new?.enabled == true { readDetails() }
            return new != status
        }
        defer { status = new }
        if new?.connected != status?.connected {
            network = nil
            if new?.connected == true { readNetworkName() }
        }
        return new != status
    }

    private func readDetails() {
        guard !isReading, let interface = reader.wireless()?.interface, !interface.isEmpty else { return }
        isReading = true
        host.execute(BSDWireless.readCommand(interface)) { [weak self] output in
            guard let self else { return }
            isReading = false
            let new = BSDWireless(output: output)
            let isConnected = status?.connected == true
            guard new != details || (isConnected && (network != new.network || status?.signal != new.signal)) else { return }
            details = new
            if isConnected {
                network = new.network
                status?.signal = new.signal
            }
            host.changed()
        }
    }

    /// The name of the network costs a process: read only when the
    /// connection changes.
    private func readNetworkName() {
        if CommandFinder.find("nmcli") != nil {
            host.execute(["nmcli", "-t", "-f", "active,ssid", "dev", "wifi"]) { [weak self] output in
                let line = output.split(whereSeparator: \.isNewline).first { $0.hasPrefix("yes:") }
                self?.network = line.map { String($0.dropFirst(4)).replacingOccurrences(of: "\\:", with: ":") }
                self?.host.changed()
            }
        } else if CommandFinder.find("iwgetid") != nil {
            host.execute(["iwgetid", "-r"]) { [weak self] output in
                let name = output.trimmingCharacters(in: .whitespacesAndNewlines)
                self?.network = name.isEmpty ? nil : name
                self?.host.changed()
            }
        }
    }

    private var caption: String? {
        guard let status, status.connected else { return nil }
        var parts: [String] = []
        if showsName, let network { parts.append(network) }
        if showsSignal, let signal = status.signal { parts.append("\(signal)%") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    func width(_ context: OpaquePointer) -> Int { statusWidth(context, caption: caption) }

    func draw(_ context: OpaquePointer, _ rect: PixelRect) {
        let status = status
        drawStatus(context, rect, caption: caption) { x, y, size in
            PanelGlyphs.wireless(context, x: x, y: y, size: size, bars: status?.bars ?? 0,
                                 enabled: status?.enabled ?? false)
        }
    }

    func activate() { openSettings() }

    private func openSettings() {
        host.open([(["nm-connection-editor"], false), (["nmtui"], true), (["iwctl"], true), (["networkmgr"], false),
                   (["wpa_gui"], false)], what: "network settings")
    }

    private func setEnabled(_ enabled: Bool) {
        if reader.hasBSDWireless {
            let interface = status?.interface ?? ""
            if !interface.isEmpty { return runAsRoot(BSDWireless.enableCommand(interface, enabled)) }
            if let card = BSDInterface.cards.first { runAsRoot(BSDWireless.setUpCommand(device: card)) }
            return
        }
        let command = CommandFinder.first([["nmcli", "radio", "wifi", enabled ? "on" : "off"],
                                           ["rfkill", enabled ? "unblock" : "block", "wlan"]])
        guard let command else { return host.report("neither nmcli nor rfkill is installed") }
        host.execute(command) { [weak self] _ in
            if self?.refresh() == true { self?.host.changed() }
        }
    }

    /// In a terminal, which asks for the password.
    private func runAsRoot(_ argv: [String]) { host.spawn(host.inTerminal(argv)) }

    private func connect(to network: WirelessNetwork) {
        guard let interface = status?.interface, !interface.isEmpty else { return }
        if let number = details?.known[network.name] {
            host.execute(BSDWireless.selectCommand(interface, number: number)) { [weak self] output in
                // This user may ask wpa_supplicant but not change it.
                if output.contains("FAIL") { self?.runAsRoot(BSDWireless.joinCommand(interface, network: network)) }
                if self?.refresh() == true { self?.host.changed() }
            }
        } else {
            runAsRoot(BSDWireless.joinCommand(interface, network: network))
        }
    }

    private var networkRows: [AppletMenuItem] {
        guard reader.hasBSDWireless, status?.enabled == true else { return [] }
        let rows = (details?.networks ?? []).prefix(15).map { network in
            AppletMenuItem("\(network.name)  \(network.signal)%" + (network.isSecured ? "" : "  (open)"),
                           checked: network.name == self.network) { [unowned self] in connect(to: network) }
        }
        return [rows.isEmpty ? .info("No networks found") : AppletMenuItem("Networks", children: Array(rows))]
    }

    func menu() -> [AppletMenuItem] {
        let status = status
        var info = "Not connected"
        if let status, status.connected {
            info = "Connected" + (network.map { " to \($0)" } ?? "") + (status.signal.map { " (\($0)%)" } ?? "")
        } else if status?.enabled == false {
            info = "Wi-Fi is off"
        }
        return [
            .info(info),
            AppletMenuItem("Wi-Fi", checked: status?.enabled ?? false) { [unowned self] in
                setEnabled(!(status?.enabled ?? false))
            },
        ] + networkRows + [
            .separator,
            AppletMenuItem("Show network name", checked: showsName) { [unowned self] in
                host.settings.set("wifi.name", !showsName)
                host.changed()
            },
            AppletMenuItem("Show signal strength", checked: showsSignal) { [unowned self] in
                host.settings.set("wifi.signal", !showsSignal)
                host.changed()
            },
            AppletMenuItem("Network settings…") { [unowned self] in openSettings() },
        ]
    }
}

// MARK: - Bluetooth

final class BluetoothApplet: PanelApplet {
    let id = "bluetooth"
    let title = "Bluetooth"
    let refreshInterval: TimeInterval? = 10

    private let host: AppletHost
    private let reader: SystemStatusReader
    private var status: BluetoothStatus?

    init(host: AppletHost, reader: SystemStatusReader = SystemStatusReader()) {
        self.host = host
        self.reader = reader
        _ = refresh()
    }

    var isAvailable: Bool { status != nil }

    func refresh() -> Bool {
        let new = reader.bluetooth()
        defer { status = new }
        return new != status
    }

    func width(_ context: OpaquePointer) -> Int { statusWidth(context, caption: nil) }

    func draw(_ context: OpaquePointer, _ rect: PixelRect) {
        let enabled = status?.enabled ?? false
        drawStatus(context, rect, caption: nil) { x, y, size in
            PanelGlyphs.bluetooth(context, x: x, y: y, size: size, enabled: enabled)
        }
    }

    func activate() { openDevices() }

    private func openDevices() {
        host.open([(["blueman-manager"], false), (["bluetoothctl"], true)], what: "Bluetooth devices")
    }

    private func setEnabled(_ enabled: Bool) {
        // rfkill turns the radio on or off, bluetoothctl the adapter.
        let script = enabled
            ? "command -v rfkill >/dev/null && rfkill unblock bluetooth; sleep 1; command -v bluetoothctl >/dev/null && bluetoothctl power on"
            : "command -v bluetoothctl >/dev/null && bluetoothctl power off; command -v rfkill >/dev/null && rfkill block bluetooth"
        host.execute(["/bin/sh", "-c", script]) { [weak self] _ in
            if self?.refresh() == true { self?.host.changed() }
        }
    }

    func menu() -> [AppletMenuItem] {
        let status = status
        var items: [AppletMenuItem] = []
        if status?.hardBlocked == true { items.append(.info("Turned off by a hardware switch")) }
        items += [
            AppletMenuItem("Bluetooth", checked: status?.enabled ?? false, enabled: status?.hardBlocked != true) {
                [unowned self] in setEnabled(!(status?.enabled ?? false))
            },
            .separator,
            AppletMenuItem("Bluetooth devices…") { [unowned self] in openDevices() },
        ]
        return items
    }
}

// MARK: - Sound

final class VolumeApplet: PanelApplet {
    let id = "volume"
    let title = "Sound"
    let refreshInterval: TimeInterval? = 30

    private let host: AppletHost
    private let tool = VolumeControl.tool()
    private var status: VolumeStatus?
    private var reading = false

    init(host: AppletHost) {
        self.host = host
        _ = refresh()
    }

    var isAvailable: Bool { tool != nil }
    private var showsPercent: Bool { host.settings.bool("volume.percent", default: false) }

    /// The mixer is read in the background; the panel repaints when it answers.
    func refresh() -> Bool {
        guard let tool, !reading else { return false }
        reading = true
        let commands = VolumeControl.readCommands(tool)
        var outputs: [String] = []
        func next(_ index: Int) {
            guard index < commands.count else {
                reading = false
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

    private func run(_ argv: [String]) {
        host.execute(argv) { [weak self] _ in _ = self?.refresh() }
    }

    private func setMuted(_ muted: Bool) {
        guard let tool else { return }
        status?.muted = muted
        host.changed()
        run(VolumeControl.muteCommand(tool, muted: muted))
    }

    private func setVolume(_ percent: Int) {
        guard let tool else { return }
        let percent = max(0, min(100, percent))
        status = VolumeStatus(percent: percent, muted: status?.muted ?? false)
        host.changed()
        run(VolumeControl.setCommand(tool, percent: percent))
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

// MARK: - Battery

final class BatteryApplet: PanelApplet {
    let id = "battery"
    let title = "Battery"
    let refreshInterval: TimeInterval? = 30

    private let host: AppletHost
    private let reader: SystemStatusReader
    private var status: BatteryStatus?

    init(host: AppletHost, reader: SystemStatusReader = SystemStatusReader()) {
        self.host = host
        self.reader = reader
        _ = refresh()
    }

    var isAvailable: Bool { status != nil }
    private var showsPercent: Bool { host.settings.bool("battery.percent", default: true) }

    func refresh() -> Bool {
        let new = reader.battery()
        defer { status = new }
        return new != status
    }

    private var caption: String? {
        guard showsPercent, let status else { return nil }
        return "\(status.percent)%"
    }

    func width(_ context: OpaquePointer) -> Int { statusWidth(context, caption: caption) }

    func draw(_ context: OpaquePointer, _ rect: PixelRect) {
        let status = status
        drawStatus(context, rect, caption: caption) { x, y, size in
            PanelGlyphs.battery(context, x: x, y: y, size: size, fraction: Double(status?.percent ?? 0) / 100,
                                charging: status?.state == .charging)
        }
    }

    func activate() {}

    func menu() -> [AppletMenuItem] {
        var info = "No battery"
        if let status {
            let state = switch status.state {
            case .charging: "charging"
            case .discharging: "on battery"
            case .full: "fully charged"
            case .unknown: "plugged in"
            }
            info = "\(status.percent)%, \(state)"
        }
        return [
            .info(info),
            AppletMenuItem("Show percentage", checked: showsPercent) { [unowned self] in
                host.settings.set("battery.percent", !showsPercent)
                host.changed()
            },
        ]
    }
}
