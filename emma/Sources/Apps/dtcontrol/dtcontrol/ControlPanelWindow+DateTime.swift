import EDSGeometry
import EDSText
import DtControlCore
import DtPanelCore
import Foundation
import MotifControls

extension ControlPanelWindow {
    func buildDateTime() {
        let clock = text(""), zone = row("Time zone", "")
        clock.isBold = true
        let tick: () -> Void = { [weak clock, weak zone] in
            tzset() // The zone may have changed in the terminal.
            clock?.text = TimeText.string(Date().timeIntervalSince1970, "%A, %-d %B %Y, %H:%M:%S")
            zone?.text = ClockSettings.zone() ?? TimeZone.current.identifier
        }
        tick()
        app.scheduler.schedule("clock", after: 1, repeating: true, tick)
        onLeave { [app] in app.scheduler.cancel("clock") }
        y += 4
        button("Change time zone…", width: 160) { [unowned self] in chooseZone() }
        y += 34
        buildClockSetting()
        buildPanelClock()
        buttons([("Calendar…", { [app] in app.start(["dtcm"]) })])
    }

    private func chooseZone() {
        let zones = ClockSettings.zones(), current = ClockSettings.zone()
        dialog = ChoiceForm(app.forms, owner: self, title: "Time zone", items: zones,
                            selected: zones.firstIndex { $0 == current }) { [app] index in
            app.runAsRoot(ClockSettings.setZone(zones[index]), what: "time zone")
        }
    }

    private func buildClockSetting() {
        let now = Date().timeIntervalSince1970
        var automatic: FormCheckBox?
        if let query = ClockSettings.automaticQuery {
            automatic = checkBox("Set the clock from the network", on: false) { [app] on in
                app.runAsRoot(ClockSettings.setAutomatic(on), what: "clock")
            }
            app.execute(query) { [weak automatic] output in automatic?.isOn = ClockSettings.isAutomatic(output) }
        }
        place(FormLabel(PixelRect(x: Self.left, y: y + 5, width: 100, height: 17), "New time"))
        let date = place(FormField(PixelRect(x: Self.left + 110, y: y, width: 110, height: 26), TimeText.string(now, "%Y-%m-%d")))
        let time = place(FormField(PixelRect(x: Self.left + 230, y: y, width: 80, height: 26), TimeText.string(now, "%H:%M")))
        button("Set", x: Self.left + 320, width: 90) { [app, unowned date, unowned time] in
            guard let command = ClockSettings.setTime(date: date.text, time: time.text) else {
                return app.report("Write the date as 2026-12-31 and the time as 23:59.")
            }
            app.runAsRoot(command, what: "clock")
        }
        y += 34
    }

    private func buildPanelClock() {
        let settings = app.settings
        section("The clock in the panel")
        checkBox("24-hour time", on: settings.bool("clock.24h", default: true)) { settings.set("clock.24h", $0) }
        checkBox("Show seconds", on: settings.bool("clock.seconds", default: false)) { settings.set("clock.seconds", $0) }
        let showsDate = settings.bool("clock.date", default: true)
        var style: FormOptionMenu?
        checkBox("Show the date", on: showsDate) {
            settings.set("clock.date", $0)
            style?.isEnabled = $0
        }
        let current = ClockDateStyle(rawValue: settings.string("clock.dateStyle", default: "long")) ?? .long
        style = option("Date format", ClockDateStyle.allCases.map(\.title),
                       selected: ClockDateStyle.allCases.firstIndex(of: current) ?? 0) {
            settings.set("clock.dateStyle", ClockDateStyle.allCases[$0].rawValue)
        }
        style?.isEnabled = showsDate
        y += 6
    }
}
