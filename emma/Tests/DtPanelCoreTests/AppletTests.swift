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

    // MARK: Wi-Fi of FreeBSD

    private let wirelessOutput = """
        wlan0: flags=8843<UP,BROADCAST,RUNNING,SIMPLEX,MULTICAST> metric 0 mtu 1500
        \tssid "Home Net" channel 6 (2437 MHz 11g ht/20) bssid 00:11:22:33:44:55
        \tstatus: associated

        --eds--
        ADDR               AID CHAN RATE RSSI IDLE  TXSEQ  RXSEQ CAPS FLAG
        00:11:22:33:44:55    1    6  54M 30.0    0   1234   5678 EPS  AQEHTR RSN WME

        --eds--
        SSID/MESH ID                      BSSID              CHAN RATE    S:N     INT CAPS
        Home Net                          00:11:22:33:44:55    6   54M  -65:-95   100 EPS  RSN HTCAP WME
        Home Net                          00:11:22:33:44:66   11   54M  -85:-95   100 EPS  RSN HTCAP WME
        Cafe                              00:11:22:33:44:77    1   54M  -80:-96   100 ES   HTCAP WME
        Old                               00:11:22:33:44:88    1   54M  -60:-96   100 EPS  WME
                                          00:11:22:33:44:99    1   54M  -60:-96   100 EPS  RSN
        0xd094d0bed0bc                    00:11:22:33:44:aa    1   54M  -60:-96   100 EPS  WPA

        --eds--
        network id / ssid / bssid / flags
        0\tHome Net\tany\t[CURRENT]
        3\t\\xd0\\x94\\xd0\\xbe\\xd0\\xbc\tany\t
        """

    func testReadsBSDWireless() {
        let wireless = BSDWireless(output: wirelessOutput)
        XCTAssertEqual(wireless.network, "Home Net")
        XCTAssertEqual(wireless.signal, 75)
        XCTAssertEqual(wireless.networks, [
            WirelessNetwork(name: "Дом", signal: 90, isSecured: true),
            WirelessNetwork(name: "Home Net", signal: 75, isSecured: true),
            WirelessNetwork(name: "Cafe", signal: 40, isSecured: false),
        ])
        XCTAssertEqual(wireless.known, ["Home Net": 0, "Дом": 3])
        XCTAssertEqual(BSDWireless(output: ""), BSDWireless(output: "\n--eds--\n--eds--\n--eds--\n"))
    }

    func testTheStateOfTheNetworkNeedsNoScan() {
        XCTAssertFalse(BSDWireless.stateCommand("wlan0")[2].contains("scan"))
        XCTAssertFalse(BSDWireless.stateCommand("wlan0")[2].contains("wpa_cli"))
        XCTAssertTrue(BSDWireless.readCommand("wlan0")[2].contains("list scan"))
    }

    func testRootCommands() {
        XCTAssertEqual(RootCommand.argv(["ifconfig", "wlan0"], find: { $0 == "sudo" ? "/usr/local/bin/sudo" : nil }),
                       ["/usr/local/bin/sudo", "ifconfig", "wlan0"])
        XCTAssertEqual(RootCommand.argv(["a", "it's"], find: { $0 == "su" ? "/usr/bin/su" : nil }),
                       ["/usr/bin/su", "root", "-c", "'a' 'it'\\''s'"])
        for script in [BSDWireless.joinScript, BSDWireless.switchScript] {
            XCTAssertFalse(script.contains("!") || script.contains("\n"))
        }
    }

    /// The real script with programs that only write down how they are called.
    func testSwitchingTheNetworkRenewsAddressAndGateway() throws {
        let programs = directory + "/bin", log = directory + "/log"
        try FileManager.default.createDirectory(atPath: programs, withIntermediateDirectories: true)
        func program(_ name: String, _ body: String) throws {
            try write("#!/bin/sh\necho \"\(name) $*\" >> \(log)\n\(body)\n", "/bin/\(name)")
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: programs + "/" + name)
        }
        try program("sysrc", "echo WPA SYNCDHCP")
        try program("service", ":")
        try program("pgrep", "exit 1")
        try program("pkill", ":")
        try program("wpa_cli", "[ \"$3\" = status ] && printf 'id=3\\nwpa_state=COMPLETED\\n'; :")
        try program("ifconfig", "[ $# = 2 ] && printf '\\tinet 192.168.1.5 netmask 0xffffff00\\n'; :")
        try program("route", "printf '    gateway: 10.0.0.1\\n  interface: wlan0\\n'")
        try write("old", "/dhclient.leases.wlan0")
        var script = BSDWireless.switchScript.replacingOccurrences(of: "/var/db/", with: directory + "/")
        for path in ["/usr/sbin/", "/sbin/"] { script = script.replacingOccurrences(of: path, with: programs + "/") }
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "sh", "wlan0", "3"]
        process.environment = ["PATH": programs + ":/usr/bin:/bin"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        XCTAssertTrue(text.contains("Connected.\nAddress: 192.168.1.5\nGateway: 10.0.0.1\nThrough: wlan0\n"), text)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory + "/dhclient.leases.wlan0"))
        let calls = try String(contentsOfFile: log, encoding: .utf8).split(separator: "\n").map(String.init)
        let order = ["service dhclient stop wlan0", "route -n delete -inet default", "ifconfig wlan0 inet 192.168.1.5 delete",
                     "wpa_cli -i wlan0 select_network 3", "service dhclient start wlan0", "wpa_cli -i wlan0 enable_network all"]
        XCTAssertEqual(calls.filter(order.contains), order)
    }

    /// The real script, on a file of the test.
    func testJoinScriptWritesTheNetwork() throws {
        let file = directory + "/wpa_supplicant.conf"
        try write("ctrl_interface=/var/run/wpa_supplicant\nnetwork={\n\tssid=\"Other\"\n\tpriority=7\n\tpsk=\"other-secret\"\n}\n",
                  "/wpa_supplicant.conf")
        func join(_ name: String, secured: String, input: String) throws -> Int32 {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            // The interface has a name that no system has: nothing is restarted.
            process.arguments = ["-c", BSDWireless.joinScript.replacingOccurrences(of: "/usr/sbin/service", with: "/nonexistent"),
                                 "sh", "eds-test0", name, secured, file]
            process.standardInput = pipe
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            pipe.fileHandleForWriting.write(Data(input.utf8))
            try pipe.fileHandleForWriting.close()
            process.waitUntilExit()
            return process.terminationStatus
        }
        _ = try join("486f6d65", secured: "1", input: "first pass\n\n")
        _ = try join("486f6d65", secured: "1", input: " a\"b\\c $HOME\n\n")
        _ = try join("43616665", secured: "0", input: "\n")
        XCTAssertEqual(try join("486f6d65", secured: "1", input: "short\n\n"), 1)
        XCTAssertEqual(try String(contentsOfFile: file, encoding: .utf8), """
            ctrl_interface=/var/run/wpa_supplicant
            network={
            \tssid="Other"
            \tpriority=7
            \tpsk="other-secret"
            }
            network={
            \tssid=486f6d65
            \tpriority=9
            \tpsk=" a"b\\c $HOME"
            }
            network={
            \tssid=43616665
            \tpriority=10
            \tkey_mgmt=NONE
            }

            """)
        let mode = try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
    }
}
