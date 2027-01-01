import EDSGeometry
import DtPanelCore
import Foundation
import MotifControls
import MotifGraphics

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
    /// The networks in reach are for the menu only: they are read when the
    /// connection changes and otherwise once a minute.
    private var lastScan = Date.distantPast
    private static let scanInterval: TimeInterval = 60

    init(host: AppletHost, reader: SystemStatusReader = SystemStatusReader()) {
        self.host = host
        self.reader = reader
        _ = refresh()
    }

    var isAvailable: Bool { status != nil }
    private var showsName: Bool { host.settings.bool("wifi.name", default: false) }
    private var showsSignal: Bool { host.settings.bool("wifi.signal", default: false) }

    /// What the panel shows. The signal moves all the time, this seldom does.
    private var face: [String] { ["\(status != nil)", "\(status?.enabled ?? false)", "\(status?.bars ?? 0)", caption ?? ""] }

    func refresh() -> Bool {
        let old = face
        update()
        return face != old
    }

    private func update() {
        var new = reader.wireless()
        if reader.hasBSDWireless {
            // Its commands tell the signal; until they answer the last one stays.
            if new?.connected == true { new?.signal = status?.signal } else { network = nil }
            if new?.connected != status?.connected { lastScan = .distantPast }
            defer { status = new }
            if new?.enabled == true { readDetails() }
            return
        }
        defer { status = new }
        if new?.connected != status?.connected {
            network = nil
            if new?.connected == true { readNetworkName() }
        }
    }

    private func readDetails() {
        guard !isReading, let interface = reader.wireless()?.interface, !interface.isEmpty else { return }
        isReading = true
        let isScan = Date().timeIntervalSince(lastScan) > Self.scanInterval - 0.5
        if isScan { lastScan = Date() }
        host.execute(isScan ? BSDWireless.readCommand(interface) : BSDWireless.stateCommand(interface)) { [weak self] output in
            guard let self else { return }
            isReading = false
            var new = BSDWireless(output: output)
            if !isScan, let details { (new.networks, new.known) = (details.networks, details.known) }
            details = new
            guard status?.connected == true else { return }
            let old = face
            if network != new.network { lastScan = .distantPast }
            network = new.network
            status?.signal = new.signal
            if face != old { host.changed() }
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
        runAsRoot(details?.known[network.name].map { BSDWireless.switchCommand(interface, number: $0) }
            ?? BSDWireless.joinCommand(interface, network: network))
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
