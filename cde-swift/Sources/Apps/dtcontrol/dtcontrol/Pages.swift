import CDEGeometry
import CDEText
import DtControlCore
import DtPanelCore
import Foundation
import MotifControls
import MotifGraphics

// The pages of the Control Panel. The panel applet settings are written to
// ~/.dt/panel-applets and announced on the bus: dtwm takes them from there
// (the keyboard languages too, through setxkbmap). The rest opens the Style
// Manager or the system's own tools.
extension ControlPanelWindow {
    // MARK: Appearance, Mouse, Startup

    func buildAppearance() {
        paragraph("The colors, fonts and backdrop of the desktop and how the windows behave.")
        buttons([("Colors…", { [app] in app.style("color") }), ("Fonts…", { [app] in app.style("font") })])
        buttons([("Backdrop…", { [app] in app.style("backdrop") }), ("Windows…", { [app] in app.style("window") })])
    }

    func buildMouse() {
        paragraph("Which hand the buttons are for, the double-click time and how fast the pointer moves.")
        buttons([("Mouse settings…", { [app] in app.style("mouse") })])
    }

    func buildStartup() {
        paragraph("What the session brings back when you log in, and what logging out asks.")
        buttons([("Session startup…", { [app] in app.style("startup") })])
    }

    // MARK: Keyboard

    func buildKeyboard() {
        let catalog = KeyboardLayoutCatalog()
        let server = app.keyboardSetup()
        var layouts = app.settings.list("keyboard.layouts")?.compactMap(KeyboardLayout.init(code:)) ?? []
        if layouts.isEmpty { layouts = server.layouts }
        let switchKey: LayoutSwitchKey? = app.settings.string("keyboard.switch").map { LayoutSwitchKey(rawValue: $0) }
            ?? server.switchKey

        section("Input languages")
        paragraph("Up to four. The panel shows the one in use; a click on it changes to the next.")
        let top = y, listWidth = 300
        let chosen = place(FormList(PixelRect(x: Self.left, y: top, width: listWidth, height: 112), layouts.map(catalog.name(of:))))
        let save = { [app] (new: [KeyboardLayout]) in
            app.settings.set("keyboard.layouts", list: new.map(\.code))
        }
        let selectedIndex = { chosen.selected.first }
        let side = Self.left + listWidth + 14
        y = top
        button("Move up", x: side, width: 130) { [unowned self] in
            guard let index = selectedIndex(), index > 0 else { return }
            layouts.swapAt(index, index - 1)
            save(layouts)
            build()
        }
        y += 32
        button("Move down", x: side, width: 130) { [unowned self] in
            guard let index = selectedIndex(), index < layouts.count - 1 else { return }
            layouts.swapAt(index, index + 1)
            save(layouts)
            build()
        }
        y += 32
        button("Remove", x: side, width: 130) { [unowned self] in
            guard let index = selectedIndex(), layouts.count > 1 else { return }
            layouts.remove(at: index)
            save(layouts)
            build()
        }
        y = top + 124

        option("Switch languages with", ["Nothing"] + LayoutSwitchKey.allCases.map(\.label),
               selected: switchKey.flatMap { LayoutSwitchKey.allCases.firstIndex(of: $0) }.map { $0 + 1 } ?? 0) { [app] index in
            app.settings.set("keyboard.switch", index == 0 ? "none" : LayoutSwitchKey.allCases[index - 1].rawValue)
            if app.settings.list("keyboard.layouts") == nil { save(layouts) }
        }

        section("Add a language")
        let all: [KeyboardLayout] = catalog.entries.flatMap { entry in
            [KeyboardLayout(entry.layout)] + entry.variants.map { KeyboardLayout(entry.layout, variant: $0.0) }
        }
        let names = all.map(catalog.name(of:))
        var shown = Array(all.indices)
        place(FormLabel(PixelRect(x: Self.left, y: y + 4, width: 60, height: 17), "Find:"))
        let search = place(FormField(PixelRect(x: Self.left + 60, y: y, width: listWidth - 60, height: 26)))
        y += 34
        let available = place(FormList(PixelRect(x: Self.left, y: y, width: listWidth, height: 132), names))
        search.onChange = { [unowned search, unowned available] in
            let needle = search.text.lowercased()
            shown = all.indices.filter { needle.isEmpty || names[$0].lowercased().contains(needle) || all[$0].code.contains(needle) }
            available.replace(shown.map { names[$0] }, selected: [])
        }
        let add = { [unowned self] in
            guard let row = available.selected.first, shown.indices.contains(row) else { return }
            let layout = all[shown[row]]
            guard !layouts.contains(layout) else { return }
            guard layouts.count < 4 else { return app.report("The keyboard can have at most four languages.") }
            layouts.append(layout)
            save(layouts)
            build()
        }
        available.onActivate = { _ in add() }
        button("Add", x: side, width: 130, action: add)
        y += 146
        if CommandFinder.find("setxkbmap") == nil {
            text("setxkbmap is not installed: the languages are kept, but the keyboard does not change.")
        }
        if !app.hasBus { text("No desktop message bus: the panel takes the change at the next login.") }
        buttons([("Typing and repeat…", { [app] in app.style("keyboard") })])
    }

    // MARK: Sound

    func buildSound() {
        guard let tool = VolumeControl.tool() else {
            paragraph("Neither PulseAudio/PipeWire (pactl) nor ALSA (amixer) is installed.")
            buttons([("System beep…", { [app] in app.style("beep") })])
            return
        }
        section("Output")
        let slider = place(FormSlider(PixelRect(x: Self.left, y: y, width: Self.contentWidth - 20, height: 40), "Volume",
                                      range: 0...150, value: 0, format: { "\($0)%" }))
        y += 48
        let mute = checkBox("Muted", on: false) { [app] muted in
            app.execute(VolumeControl.muteCommand(tool, muted: muted))
        }
        slider.onChange = { [app] value in app.execute(VolumeControl.setCommand(tool, percent: value)) }
        app.background({
            VolumeControl.parse(VolumeControl.readCommands(tool).map(ControlApp.capture), tool: tool)
        }) { [weak slider, weak mute] status in
            guard let status else { return }
            slider?.value = status.percent
            mute?.isOn = status.muted
        }
        y += 6
        buttons([("Sound mixer…", { [app] in
                     app.open([(["pavucontrol"], false), (["pavucontrol-qt"], false), (["alsamixer"], true)], what: "sound mixer")
                 }),
                 ("System beep…", { [app] in app.style("beep") })])
    }

    // MARK: Display

    func buildDisplay() {
        for item in app.displayRows { row(item.name, item.value) }
        y += 12
        buttons([("Screen saver and lock…", { [app] in app.style("screen") }), ("Backdrop…", { [app] in app.style("backdrop") })])
        if CommandFinder.find("arandr") != nil {
            buttons([("Screen layout…", { [app] in app.start(["arandr"]) })])
        }
    }

    // MARK: Date & Time

    func buildDateTime() {
        let settings = app.settings
        let clock = text("")
        clock.isBold = true
        let tick: () -> Void = { [weak clock] in clock?.text = TimeText.string(Date().timeIntervalSince1970, "%A, %-d %B %Y, %H:%M:%S", .user) }
        tick()
        app.scheduler.schedule("clock", after: 1, repeating: true, tick)
        onLeave { [app] in app.scheduler.cancel("clock") }
        text("Time zone: " + TimeZone.current.identifier)
        y += 4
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
        buttons([("Calendar…", { [app] in app.start(["dtcm"]) })])
    }

    // MARK: Network, Bluetooth, Power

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
        if wireless.connected, CommandFinder.find("nmcli") != nil {
            app.execute(["nmcli", "-t", "-f", "active,ssid", "dev", "wifi"]) { [weak state] output in
                let line = output.split(whereSeparator: \.isNewline).first { $0.hasPrefix("yes:") }
                if let name = line?.dropFirst(4), !name.isEmpty { state?.text = "Connected to \(name)" }
            }
        }
        if reader.hasBSDWireless, wireless.connected {
            app.execute(BSDWireless.readCommand(wireless.interface)) { [weak state] output in
                let details = BSDWireless(output: output)
                guard let name = details.network else { return }
                state?.text = "Connected to \(name)" + (details.signal.map { " (\($0)%)" } ?? "")
            }
        }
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
        y += 6
        networkButtons()
    }

    private func networkButtons() {
        buttons([("Network connections…", { [app] in
            app.open([(["nm-connection-editor"], false), (["nmtui"], true), (["iwctl"], true), (["networkmgr"], false), (["wpa_gui"], false)], what: "network settings")
        })])
    }

    func buildBluetooth() {
        guard let status = SystemStatusReader().bluetooth() else {
            paragraph("This computer has no Bluetooth.")
            return
        }
        row("State", status.hardBlocked ? "Off (switched off on the computer)" : status.enabled ? "On" : "Off")
        y += 6
        checkBox("Bluetooth on", on: status.enabled, enabled: !status.hardBlocked) { [app, unowned self] on in
            let script = on
                ? "command -v rfkill >/dev/null && rfkill unblock bluetooth; sleep 1; command -v bluetoothctl >/dev/null && bluetoothctl power on"
                : "command -v bluetoothctl >/dev/null && bluetoothctl power off; command -v rfkill >/dev/null && rfkill block bluetooth"
            app.execute(["sh", "-c", script]) { [weak self] _ in self?.build() }
        }
        y += 6
        buttons([("Devices…", { [app] in
            app.open([(["blueman-manager"], false), (["bluetoothctl"], true)], what: "Bluetooth devices")
        })])
    }

    func buildPower() {
        guard let battery = SystemStatusReader().battery() else {
            paragraph("This computer has no battery: it runs on mains power.")
            return
        }
        row("Battery", "\(battery.percent)%")
        let state: String = switch battery.state {
        case .charging: "Charging"
        case .discharging: "On battery"
        case .full: "Fully charged"
        case .unknown: "Unknown"
        }
        row("State", state)
        y += 12
        buttons([("Screen saver and lock…", { [app] in app.style("screen") })])
    }

    // MARK: Panel

    func buildPanel() {
        let settings = app.settings
        section("Launch button")
        option("Show", LaunchButtonFace.allCases.map(\.title),
               selected: LaunchButtonFace.allCases.firstIndex(of: LaunchButtonFace(settings)) ?? 0) {
            settings.set(LaunchButtonFace.settingsKey, LaunchButtonFace.allCases[$0].rawValue)
        }
        y += 4
        section("Applets")
        paragraph("What the panel shows next to the clock. The right mouse button on an applet has its own settings.")
        var hidden = Set(settings.list("applets.hidden") ?? [])
        for (id, title) in PanelAppletInfo.all {
            checkBox(title, on: !hidden.contains(id)) { on in
                if on { hidden.remove(id) } else { hidden.insert(id) }
                settings.set("applets.hidden", list: hidden.sorted())
            }
        }
        y += 4
        section("Coming later")
        button("Configure panel…", enabled: false) {}
        button("Task manager…", x: Self.left + 200, enabled: false) {}
        y += 36
        paragraph("Both are also in the menu of the right mouse button on the panel; they come in a later version.")
    }

    // MARK: About

    func buildAbout() {
        let info = SystemInfo()
        for item in info.desktop { row(item.name, item.value) }
        section("System")
        for item in info.system + app.displayRows.filter({ $0.name == "X server" }) { row(item.name, item.value) }
        section("Libraries")
        let labels = LibraryProbe.all.map { row($0.name, "…") }
        app.background({ SystemInfo().libraries }) { rows in
            for (label, row) in zip(labels, rows) { label.text = row.value }
        }
    }
}
