import EDSGeometry
import DtPanelCore
import Foundation
import MotifControls
import MotifGraphics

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
