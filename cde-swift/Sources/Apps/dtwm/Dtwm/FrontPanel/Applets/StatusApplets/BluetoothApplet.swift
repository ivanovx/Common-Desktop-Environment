import CDEGeometry
import DtPanelCore
import Foundation
import MotifControls
import MotifGraphics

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
