import DtPanelCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics

/// The LCD clock: time on the first line, the date below.
final class ClockApplet: PanelApplet {
    let id = "clock"
    let title = "Clock"
    let isAvailable = true

    enum DateStyle: String, CaseIterable {
        case long, short, numeric, iso

        var label: String {
            switch self {
            case .long: "Fri 25 Dec 2026"
            case .short: "25 Dec"
            case .numeric: "25.12.2026"
            case .iso: "2026-12-25"
            }
        }
    }

    private let host: AppletHost
    private let timeFormatter = DateFormatter()
    private let dateFormatter = DateFormatter()
    private var time = ""
    private var date = ""

    init(host: AppletHost) {
        self.host = host
        timeFormatter.locale = Locale(identifier: "en_US_POSIX")
        configure()
        _ = refresh()
    }

    var use24Hour: Bool { host.settings.bool("clock.24h", default: true) }
    var showsSeconds: Bool { host.settings.bool("clock.seconds", default: false) }
    var showsDate: Bool { host.settings.bool("clock.date", default: true) }
    var dateStyle: DateStyle { DateStyle(rawValue: host.settings.string("clock.dateStyle", default: "long")) ?? .long }

    private func configure() {
        timeFormatter.dateFormat = (use24Hour ? "HH:mm" : "h:mm") + (showsSeconds ? ":ss" : "")
        switch dateStyle {
        case .long:
            dateFormatter.locale = Locale.current
            dateFormatter.setLocalizedDateFormatFromTemplate("EEE d MMM y")
        case .short:
            dateFormatter.locale = Locale.current
            dateFormatter.setLocalizedDateFormatFromTemplate("d MMM")
        case .numeric:
            dateFormatter.locale = Locale(identifier: "en_US_POSIX")
            dateFormatter.dateFormat = "dd.MM.yyyy"
        case .iso:
            dateFormatter.locale = Locale(identifier: "en_US_POSIX")
            dateFormatter.dateFormat = "yyyy-MM-dd"
        }
    }

    func refresh() -> Bool {
        let now = Date()
        var newDate = showsDate ? dateFormatter.string(from: now) : ""
        if !use24Hour {
            let half = Calendar.current.component(.hour, from: now) < 12 ? "AM" : "PM"
            newDate = newDate.isEmpty ? half : "\(half) · \(newDate)"
        }
        let newTime = timeFormatter.string(from: now)
        defer { time = newTime; date = newDate }
        return newTime != time || newDate != date
    }

    func width(_ context: OpaquePointer) -> Int {
        // The width of "88:88" keeps the clock still while the digits change.
        let digits = String(time.map { $0 == ":" ? ":" : "8" })
        return PanelControls.lcdClockWidth(context, time: digits, date: date)
    }

    func draw(_ context: OpaquePointer, _ rect: PixelRect) {
        PanelControls.lcdClock(context, rect, time: time, date: date)
    }

    func activate() {
        host.spawn([LaunchMenuModel.desktopBinary("dtcm")])
    }

    private func change(_ key: String, _ value: String) {
        host.settings.set(key, value)
        configure()
        _ = refresh()
        host.changed()
    }

    func menu() -> [AppletMenuItem] {
        [
            AppletMenuItem("Calendar…") { [unowned self] in activate() },
            .separator,
            AppletMenuItem("24-hour clock", checked: use24Hour) { [unowned self] in
                change("clock.24h", use24Hour ? "false" : "true")
            },
            AppletMenuItem("Show seconds", checked: showsSeconds) { [unowned self] in
                change("clock.seconds", showsSeconds ? "false" : "true")
            },
            AppletMenuItem("Show date", checked: showsDate) { [unowned self] in
                change("clock.date", showsDate ? "false" : "true")
            },
            AppletMenuItem("Date format", children: DateStyle.allCases.map { style in
                AppletMenuItem(style.label, checked: style == dateStyle, enabled: showsDate) { [unowned self] in
                    change("clock.dateStyle", style.rawValue)
                }
            }),
        ]
    }
}
