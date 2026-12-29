import DtControlCore
import DtPanelCore
import Foundation
import MotifControls
import CDEGeometry

extension ControlPanelWindow {
    func buildNetwork() {
        let reader = SystemStatusReader()
        guard let wireless = reader.wireless() else {
            paragraph("This computer has no Wi-Fi.")
            networkButtons()
            return
        }
        section("Wi-Fi")
        if !wireless.interface.isEmpty { row("Interface", wireless.interface) }
        let state = row("State", wireless.enabled ? (wireless.connected ? "Connected" : "Not connected") : "Off")
        if let signal = wireless.signal { row("Signal", "\(signal)%") }
        y += 6
        checkBox("Wi-Fi on", on: wireless.enabled) { [app, unowned self] on in
            if reader.hasBSDWireless {
                let command = !wireless.interface.isEmpty ? BSDWireless.enableCommand(wireless.interface, on)
                    : BSDInterface.cards.first.map { BSDWireless.setUpCommand(device: $0) }
                // sudo or su asks for the password in the terminal.
                if let command { app.open([(command, true)], what: "network settings") }
                return
            }
            guard let command = CommandFinder.first([["nmcli", "radio", "wifi", on ? "on" : "off"],
                                                     ["rfkill", on ? "unblock" : "block", "wlan"]]) else {
                return app.report("Neither nmcli nor rfkill is installed.")
            }
            app.execute(command) { [weak self] _ in self?.build() }
        }
        if wireless.enabled { buildNetworks(reader, wireless, state) }
        y += 6
        networkButtons()
    }

    /// The networks in reach, and the button that connects to one.
    private func buildNetworks(_ reader: SystemStatusReader, _ wireless: WirelessStatus, _ state: FormLabel) {
        let interface = wireless.interface
        let hasManager = CommandFinder.find("nmcli") != nil
        guard reader.hasBSDWireless ? !interface.isEmpty : hasManager else { return }
        section("Networks")
        let list = place(FormList(PixelRect(x: Self.left, y: y, width: 400, height: 200), ["Looking for networks…"]))
        var networks: [WirelessNetwork] = [], known: [String: Int] = [:]
        let show = { [weak list, weak state] (found: [WirelessNetwork], current: String?) in
            networks = found
            let rows = found.map { "\($0.name)  \($0.signal)%" + ($0.isSecured ? "" : "  (open)") + ($0.name == current ? "  — connected" : "") }
            list?.replace(rows.isEmpty ? ["No networks found"] : rows, selected: [])
            if let current { state?.text = "Connected to \(current)" }
        }
        let read = { [app] in
            if reader.hasBSDWireless {
                app.execute(BSDWireless.readCommand(interface)) { output in
                    let details = BSDWireless(output: output)
                    known = details.known
                    show(details.networks, wireless.connected ? details.network : nil)
                }
            } else {
                app.execute(NetworkManagerWireless.listCommand) { output in
                    let status = NetworkManagerWireless(output: output)
                    show(status.networks, status.network)
                }
            }
        }
        let connect = { [app, unowned list] in
            guard let row = list.selected.first, networks.indices.contains(row) else { return }
            let network = networks[row]
            guard reader.hasBSDWireless else {
                return app.open([(NetworkManagerWireless.connectCommand(network), true)], what: "network")
            }
            let join = { app.open([(BSDWireless.joinCommand(interface, network: network), true)], what: "network") }
            guard let number = known[network.name] else { return join() }
            app.execute(BSDWireless.selectCommand(interface, number: number)) { output in
                // This user may ask wpa_supplicant but not change it.
                if output.contains("FAIL") { join() } else { read() }
            }
        }
        list.onActivate = { _ in connect() }
        let top = y
        button("Connect", x: Self.left + 414, width: 120, action: connect)
        y += 32
        button("Look again", x: Self.left + 414, width: 120, action: read)
        y = top + 210
        read()
    }

    private func networkButtons() {
        buttons([("Network connections…", { [app] in
            app.open([(["nm-connection-editor"], false), (["nmtui"], true), (["iwctl"], true), (["networkmgr"], false), (["wpa_gui"], false)], what: "network settings")
        })])
    }
}
