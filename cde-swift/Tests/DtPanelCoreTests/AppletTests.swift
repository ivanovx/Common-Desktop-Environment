@testable import DtPanelCore
import Foundation
import XCTest

final class AppletTests: XCTestCase {
    private var directory = ""

    override func setUpWithError() throws {
        directory = NSTemporaryDirectory() + "applets-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: directory)
    }

    private func write(_ text: String, _ path: String) throws {
        let full = directory + path
        try FileManager.default.createDirectory(atPath: (full as NSString).deletingLastPathComponent,
                                                withIntermediateDirectories: true)
        try text.write(toFile: full, atomically: true, encoding: .utf8)
    }

    func testSettingsRoundTrip() {
        let path = directory + "/.dt/panel-applets"
        let settings = AppletSettings(path: path)
        XCTAssertTrue(settings.bool("clock.24h", default: true))
        settings.set("clock.24h", false)
        settings.set("keyboard.layouts", list: ["us", "bg(phonetic)"])
        let again = AppletSettings(path: path)
        XCTAssertFalse(again.bool("clock.24h", default: true))
        XCTAssertEqual(again.list("keyboard.layouts"), ["us", "bg(phonetic)"])
        XCTAssertEqual(AppletSettings.parse("# x\n a = b \nbad\n=c\n"), ["a": "b"])
    }

    func testKeyboardLayouts() {
        XCTAssertEqual(KeyboardLayout(code: "bg(phonetic)"), KeyboardLayout("bg", variant: "phonetic"))
        XCTAssertEqual(KeyboardLayout("bg", variant: "phonetic").code, "bg(phonetic)")
        XCTAssertEqual(KeyboardLayout("us").shortLabel, "US")

        let setup = KeyboardSetup(rulesNames: ["evdev", "pc105", "us,bg", ",phonetic", "grp:alt_shift_toggle,ctrl:nocaps"])
        XCTAssertEqual(setup.layouts, [KeyboardLayout("us"), KeyboardLayout("bg", variant: "phonetic")])
        XCTAssertEqual(setup.switchKey, .altShift)
        XCTAssertEqual(setup.setxkbmapArguments(switchKey: .winSpace),
                       ["setxkbmap", "-layout", "us,bg", "-variant", ",phonetic", "-option", "",
                        "-option", "ctrl:nocaps", "-option", "grp:win_space_toggle"])
        XCTAssertEqual(setup.setxkbmapArguments(switchKey: nil).suffix(2), ["-option", "ctrl:nocaps"])

        let catalog = KeyboardLayoutCatalog(text: """
        ! model
          pc105           Generic 105-key PC
        ! layout
          us              English (US)
          bg              Bulgarian
        ! variant
          phonetic        bg: Bulgarian (traditional phonetic)
        ! option
          grp:toggle      Right Alt
        """)
        XCTAssertEqual(catalog.entries.map(\.layout), ["bg", "us"])
        XCTAssertEqual(catalog.entries.first?.variants.map(\.0), ["phonetic"])
        XCTAssertEqual(catalog.name(of: KeyboardLayout("bg", variant: "phonetic")), "Bulgarian (traditional phonetic)")
        XCTAssertEqual(catalog.name(of: KeyboardLayout("xx")), "xx")
    }

    func testSystemStatus() throws {
        let reader = SystemStatusReader(root: directory)
        XCTAssertNil(reader.wireless())
        XCTAssertNil(reader.bluetooth())
        XCTAssertNil(reader.battery())

        try write("up", "/sys/class/net/wlan0/operstate")
        try FileManager.default.createDirectory(atPath: directory + "/sys/class/net/wlan0/wireless",
                                                withIntermediateDirectories: true)
        try write("up", "/sys/class/net/eth0/operstate")
        try write("Inter-| sta-|\n face | tus |\n wlan0: 0000   54.  -56.  -256  0 0\n", "/proc/net/wireless")
        try write("wlan", "/sys/class/rfkill/rfkill0/type")
        try write("0", "/sys/class/rfkill/rfkill0/soft")
        try write("0", "/sys/class/rfkill/rfkill0/hard")
        try write("bluetooth", "/sys/class/rfkill/rfkill1/type")
        try write("1", "/sys/class/rfkill/rfkill1/soft")
        try write("0", "/sys/class/rfkill/rfkill1/hard")
        try write("Mains", "/sys/class/power_supply/AC/type")
        try write("Battery", "/sys/class/power_supply/BAT0/type")
        try write("42", "/sys/class/power_supply/BAT0/capacity")
        try write("Discharging", "/sys/class/power_supply/BAT0/status")

        let wifi = try XCTUnwrap(reader.wireless())
        XCTAssertEqual(wifi.interface, "wlan0")
        XCTAssertTrue(wifi.enabled && wifi.connected)
        XCTAssertEqual(wifi.signal, 77)
        XCTAssertEqual(wifi.bars, 4)
        XCTAssertEqual(reader.bluetooth(), BluetoothStatus(enabled: false, hardBlocked: false))
        XCTAssertEqual(reader.battery(), BatteryStatus(percent: 42, state: .discharging))

        XCTAssertEqual(WirelessStatus(interface: "wlan0", enabled: true, connected: true, signal: nil).bars, 4)

        try write("1", "/sys/class/rfkill/rfkill0/soft")
        XCTAssertEqual(reader.wireless()?.enabled, false)
        XCTAssertEqual(reader.wireless()?.bars, 0)
    }

    func testVolume() {
        let pactl = VolumeControl.parse(["Volume: front-left: 45000 /  68% / -10.00 dB,   front-right: 45000 /  68%",
                                         "Mute: yes"], tool: .pactl)
        XCTAssertEqual(pactl, VolumeStatus(percent: 68, muted: true))
        XCTAssertEqual(pactl?.level, 0)
        let amixer = VolumeControl.parse(["Simple mixer control 'Master',0\n  Mono: Playback 20 [31%] [-30.00dB] [on]"],
                                         tool: .amixer)
        XCTAssertEqual(amixer, VolumeStatus(percent: 31, muted: false))
        XCTAssertEqual(amixer?.level, 1)
        XCTAssertNil(VolumeControl.parse([""], tool: .pactl))
        XCTAssertEqual(VolumeControl.setCommand(.amixer, percent: 120), ["amixer", "-q", "set", "Master", "100%"])
    }

    func testCommandFinder() throws {
        try write("#!/bin/sh\n", "/bin/tool")
        chmod(directory + "/bin/tool", 0o755)
        XCTAssertEqual(CommandFinder.find("tool", path: directory + "/bin"), directory + "/bin/tool")
        XCTAssertNil(CommandFinder.find("no-such-tool-here", path: directory + "/bin"))
        XCTAssertEqual(VolumeControl.tool(path: directory + "/bin"), nil)
    }

    func testFreeBSDTools() {
        let status = VolumeControl.parse(["vol.volume=0.75:0.75", "vol.mute=1"], tool: .mixer)
        XCTAssertEqual(status, VolumeStatus(percent: 75, muted: true))
        XCTAssertEqual(VolumeControl.setCommand(.mixer, percent: 40), ["mixer", "vol.volume=0.40"])
        XCTAssertEqual(VolumeControl.muteCommand(.mixer, muted: false), ["mixer", "vol.mute=0"])
        let ifconfig = "wlan0: flags=8843<UP,BROADCAST,RUNNING> mtu 1500\n\tssid \"Home Net\" channel 6 (2437 MHz 11g ht/20)\n"
        XCTAssertEqual(WirelessStatus.networkName(ifconfig: ifconfig), "Home Net")
        XCTAssertNil(WirelessStatus.networkName(ifconfig: "\tssid \"\" channel 1\n"))
        // Linux has no sysctlbyname: nil, not a crash.
        #if os(Linux)
        XCTAssertNil(Sysctl.integer("hw.ncpu"))
        #endif
    }
}
