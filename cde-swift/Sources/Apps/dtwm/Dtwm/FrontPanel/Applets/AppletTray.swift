import DtPanelCore
import Foundation
import MotifDesktop

/// The applets at the right end of the panel, in the order the user chose.
/// Each refreshes at its own pace; the tray tells the window manager how
/// often to wake it, so an idle panel has no timer faster than it needs.
final class AppletTray {
    static let defaultOrder = ["keyboard", "wifi", "bluetooth", "volume", "battery", "clock"]

    let host: AppletHost
    let clock: ClockApplet
    let keyboard: KeyboardApplet?
    private(set) var applets: [PanelApplet] = []
    private var lastRefresh: [String: Date] = [:]

    init(host: AppletHost, keyboard backend: KeyboardBackend?) {
        self.host = host
        clock = ClockApplet(host: host)
        keyboard = backend.map { KeyboardApplet(host: host, backend: $0) }
        var all: [PanelApplet] = keyboard.map { [$0] } ?? []
        all += [WirelessApplet(host: host), BluetoothApplet(host: host), VolumeApplet(host: host),
                BatteryApplet(host: host), clock] as [PanelApplet]
        let saved = host.settings.list("applets.order") ?? []
        let order = saved + Self.defaultOrder.filter { !saved.contains($0) }
        applets = all.sorted { (order.firstIndex(of: $0.id) ?? .max) < (order.firstIndex(of: $1.id) ?? .max) }
    }

    private var hidden: Set<String> { Set(host.settings.list("applets.hidden") ?? []) }

    func isShown(_ applet: PanelApplet) -> Bool { applet.isAvailable && !hidden.contains(applet.id) }

    /// What the panel draws, left to right.
    var shown: [PanelApplet] { applets.filter(isShown) }

    func applet(_ id: String) -> PanelApplet? { applets.first { $0.id == id } }

    /// How often to look whether the hardware of an applet has come: a radio
    /// whose driver loads after the login, or one that is plugged in.
    private static let searchInterval: TimeInterval = 60

    /// Applets that are not hidden are refreshed, also without their hardware.
    private func interval(of applet: PanelApplet) -> TimeInterval? {
        guard !hidden.contains(applet.id), let interval = applet.refreshInterval else { return nil }
        return applet.isAvailable ? interval : max(interval, Self.searchInterval)
    }

    /// The shortest refresh interval of the applets.
    var refreshInterval: TimeInterval? { applets.compactMap(interval).min() }

    /// Refreshes the applets whose time has come; true when one looks different.
    func refreshDue(now: Date = Date()) -> Bool {
        var changed = false
        for applet in applets {
            guard let interval = interval(of: applet) else { continue }
            if let last = lastRefresh[applet.id], now.timeIntervalSince(last) < interval - 0.5 { continue }
            lastRefresh[applet.id] = now
            if applet.refresh() { changed = true }
        }
        return changed
    }

    // MARK: arranging

    private func setHidden(_ id: String, _ hide: Bool) {
        var set = hidden
        if hide { set.insert(id) } else { set.remove(id) }
        host.settings.set("applets.hidden", list: set.sorted())
        host.changed()
    }

    private func move(_ id: String, by offset: Int) {
        // Among the shown ones: that is what the user sees move.
        let visible = shown.map(\.id)
        guard let index = visible.firstIndex(of: id), visible.indices.contains(index + offset) else { return }
        let other = visible[index + offset]
        guard let a = applets.firstIndex(where: { $0.id == id }),
              let b = applets.firstIndex(where: { $0.id == other }) else { return }
        applets.swapAt(a, b)
        host.settings.set("applets.order", list: applets.map(\.id))
        host.changed()
    }

    /// Every applet, checked when it is in the panel.
    private var appletList: [AppletMenuItem] {
        applets.map { other in
            AppletMenuItem(other.title + (other.isAvailable ? "" : " (not available)"),
                           checked: isShown(other), enabled: other.isAvailable) { [unowned self] in
                setHidden(other.id, isShown(other))
            }
        }
    }

    /// The Control Panel page of each applet.
    static let controlPanelPages = ["keyboard": "keyboard", "wifi": "network", "bluetooth": "bluetooth",
                                    "volume": "sound", "battery": "power", "clock": "datetime"]

    private var taskManagerItem: AppletMenuItem {
        AppletMenuItem("Task manager…") { [host] in host.spawn([LaunchMenuModel.desktopBinary("dttaskman")]) }
    }

    /// What the Launch button shows.
    private var launchButtonFaces: [AppletMenuItem] {
        let current = LaunchButtonFace(host.settings)
        return LaunchButtonFace.allCases.map { face in
            AppletMenuItem(face.title, checked: face == current) { [host] in
                host.settings.set(LaunchButtonFace.settingsKey, face.rawValue)
                host.changed()
            }
        }
    }

    /// The menu of the panel itself. Configure panel is there to come: it
    /// is shown, but not yet enabled.
    func panelMenu() -> [AppletMenuItem] {
        [
            AppletMenuItem("Configure panel…", enabled: false),
            taskManagerItem,
            .separator,
            AppletMenuItem("Launch button", children: launchButtonFaces),
            AppletMenuItem("Panel applets", children: appletList),
            AppletMenuItem("Control Panel…") { [host] in host.openControlPanel("panel") },
        ]
    }

    /// The menu of `applet`: its own settings, then the arrangement.
    func menu(for applet: PanelApplet) -> [AppletMenuItem] {
        let visible = shown.map(\.id)
        let index = visible.firstIndex(of: applet.id) ?? 0
        let list = appletList
        let page = Self.controlPanelPages[applet.id] ?? ""
        return applet.menu() + [
            AppletMenuItem("Control Panel…") { [host] in host.openControlPanel(page) },
            taskManagerItem,
            .separator,
            AppletMenuItem("Move left", enabled: index > 0) { [unowned self] in move(applet.id, by: -1) },
            AppletMenuItem("Move right", enabled: index < visible.count - 1) { [unowned self] in
                move(applet.id, by: 1)
            },
            AppletMenuItem("Remove from panel") { [unowned self] in setHidden(applet.id, true) },
            AppletMenuItem("Panel applets", children: list),
        ]
    }
}
