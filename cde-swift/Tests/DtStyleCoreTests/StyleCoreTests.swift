import DtSvcCore
import XCTest
@testable import DtStyleCore

final class PaletteTests: XCTestCase {
    private var root = ""

    override func setUpWithError() throws {
        root = NSTemporaryDirectory() + "dtstyle-" + UUID().uuidString
        for directory in ["top/palettes", "top/share/palettes", "home/.dt/palettes", "etc"] {
            try FileManager.default.createDirectory(atPath: "\(root)/\(directory)", withIntermediateDirectories: true)
        }
    }

    override func tearDown() { try? FileManager.default.removeItem(atPath: root) }

    private func write(_ text: String, _ path: String) throws { try text.write(toFile: "\(root)/\(path)", atomically: true, encoding: .utf8) }
    private var store: PaletteStore {
        PaletteStore(environment: ["CDE_INSTALLATION_TOP": root + "/top", "CDE_CONFIGURATION_TOP": root + "/etc", "HOME": root + "/home",
                                   "LANG": "de_DE.UTF-8"])
    }

    func testColors() {
        XCTAssertEqual(RGB(hex: "#af35bfa1fb00"), RGB(red: 0xaf35, green: 0xbfa1, blue: 0xfb00))
        XCTAssertEqual(RGB(hex: "#fff"), RGB(red: 0xf000, green: 0xf000, blue: 0xf000))
        XCTAssertEqual(RGB(hex: "#0102ff"), RGB(red: 0x0100, green: 0x0200, blue: 0xff00))
        XCTAssertNil(RGB(hex: "red"))
        XCTAssertNil(RGB(hex: "#12"))
        XCTAssertEqual(RGB(red: 1, green: 0xabcd, blue: 0xffff).hex, "#0001abcdffff")
    }

    func testParsing() {
        let palette = Palette(name: "A", text: "#111111111111\nnonsense\n#222222222222\n")
        XCTAssertEqual(palette?.colors.count, 8)
        XCTAssertEqual(palette?.colors[1], Palette.fallback)
        XCTAssertEqual(palette?.colors[2].red, 0x2222)
        XCTAssertNil(Palette(name: "A", text: "hello\n"))
        XCTAssertEqual(Palette(name: "A", text: palette!.text), palette)
    }

    func testStore() throws {
        for name in ["Alpine", "Sand", "Black"] { try write("#111111111111\n", "top/palettes/\(name).dp") }
        try write("#333333333333\n", "home/.dt/palettes/Sand.dp")
        try write("! names\nPalettes*Alpine.desc: Alpin\n", "top/share/palettes/desc.de_DE.UTF-8")
        XCTAssertEqual(store.load().map(\.name), ["Alpine", "Sand"])
        XCTAssertEqual(store.load()[1].colors[0].red, 0x3333, "the user's palette wins")
        XCTAssertEqual(store.load(showsMonochrome: true).map(\.name), ["Alpine", "Black", "Sand"])
        XCTAssertEqual(store.titles(), ["Alpine": "Alpin"])

        try store.delete("Sand")
        XCTAssertEqual(store.load().map(\.name), ["Alpine"], "the one of the system stays hidden")
        try store.save(Palette(name: "Sand", colors: []))
        XCTAssertEqual(store.load().map(\.name), ["Alpine", "Sand"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: root + "/top/palettes/Sand.dp"))
    }

    func testNames() {
        XCTAssertNil(PaletteStore.problem(withName: "Mine"))
        XCTAssertEqual(PaletteStore.problem(withName: ""), .empty)
        XCTAssertEqual(PaletteStore.problem(withName: "a b"), .badCharacter)
        XCTAssertEqual(PaletteStore.problem(withName: "../x"), .badCharacter)
        XCTAssertEqual(PaletteStore.problem(withName: "12345678901"), .tooLong)
    }

    func testResources() {
        var colors = [RGB](repeating: .black, count: 8)
        colors[1] = .white
        let palette = Palette(name: "Mine", colors: colors)
        XCTAssertEqual(ColorResources.text(palette, use: .standard, screen: 0, writesColors: true),
                       "*0*ColorPalette: Mine.dp\n*background: #FFFFFFFFFFFF\n*foreground: #000000000000\n")
        XCTAssertEqual(ColorResources.text(palette, use: .high, screen: 1, writesColors: false), "*1*ColorPalette: Mine.dp\n")
        XCTAssertEqual(ColorUse(resource: "high_color"), .high)
        XCTAssertEqual(ColorUse(resource: nil), .standard)
    }

    func testHue() {
        for color in [RGB(red: 65535, green: 0, blue: 0), RGB(red: 0x1234, green: 0x8000, blue: 0xffff), RGB(red: 900, green: 900, blue: 900)] {
            let back = HSV(color).rgb
            XCTAssertEqual(Int(back.red), Int(color.red), accuracy: 1)
            XCTAssertEqual(Int(back.green), Int(color.green), accuracy: 1)
            XCTAssertEqual(Int(back.blue), Int(color.blue), accuracy: 1)
        }
        XCTAssertEqual(HSV(RGB(red: 0, green: 65535, blue: 0)).hue, 120)
    }
}

final class SettingsTests: XCTestCase {
    func testFonts() {
        let choices = FontChoice.choices { $0 == "numFonts" ? "2" : $0 == "userFont2" ? "-a-b-medium-r-normal--14-*-*-*-c-*-iso8859-1:" : nil }
        XCTAssertEqual(choices.count, 2)
        XCTAssertEqual(choices[0], FontChoice.standard[0])
        XCTAssertEqual(FontChoice.standard.map(\.pixelSize), [10, 12, 14, 17, 18, 20, 24])
        XCTAssertEqual(FontChoice(system: choices[1].user, user: "").pixelSize, 14)
        let text = choices[1].resources
        XCTAssertTrue(text.contains("*FontList: -dt-interface system-medium-r-normal-xs*"))
        XCTAssertTrue(text.contains("*Font: -a-b-medium-r-normal--14-*-*-*-c-*-iso8859-1\n"))
        XCTAssertTrue(text.contains("*FontSet: -a-b-medium-r-normal--14-*-*-*-c-*-*-*\n"))
        XCTAssertEqual(FontChoice.fontSet("one;two=TAG"), "one,two")
        XCTAssertEqual(FontChoice.index(in: choices, systemFont: choices[1].system + " ", userFont: choices[1].user), 1)
        XCTAssertNil(FontChoice.index(in: choices, systemFont: "x", userFont: nil))
        // Every line is an entry for the session manager.
        XCTAssertEqual(ResourceEntries(text).entries.count, 11)
    }

    func testPointer() {
        var pointer = PointerSettings(map: [1, 2, 3, 4, 5], acceleration: 2, threshold: 4, doubleClick: 500)
        XCTAssertFalse(pointer.isLeftHanded)
        pointer.isLeftHanded = true
        XCTAssertEqual(pointer.property, "5 3_2_1_4_5 2 4 *multiClickTime:500\n")
        pointer.isLeftHanded = false
        XCTAssertEqual(pointer.map, [1, 2, 3, 4, 5])
        pointer.map = [1, 2]
        pointer.isLeftHanded = true
        XCTAssertEqual(pointer.map, [2, 1])
        XCTAssertTrue(PointerSettings.button2Transfers(nil))
        XCTAssertFalse(PointerSettings.button2Transfers("True"))
    }

    func testScreen() {
        var screen = ScreenSettings(saver: 600, lock: 0, cycle: 180, timeoutScale: nil, lockoutScale: 45)
        XCTAssertEqual(screen, ScreenSettings(saverMinutes: 10, lockMinutes: 45, cycleMinutes: 3, isSaverOn: true, isLockOn: false))
        XCTAssertEqual(screen.serverTimeout, 600)
        XCTAssertEqual(screen.scaleResources, "Dtstyle*lockoutScale: 45\n")
        screen.isLockOn = true
        screen.lockMinutes = 5
        XCTAssertEqual(screen.serverTimeout, 300)
        (screen.isLockOn, screen.isSaverOn) = (false, false)
        XCTAssertEqual(screen.property(preferBlanking: 0, allowExposures: 1), [0, 0, 180, 0, 1])
    }

    func testSavers() {
        let titles = ["StartDtscreenQix": "Spinning Lines", "StartDtscreenBlank": "Blank Screen", "Mine": "A"]
        let all = SaverChoice.list(variable: "StartDtscreenQix Gone StartDtscreenBlank StartDtscreenQix", actions: []) { titles[$0] }
        XCTAssertEqual(all.map(\.action), ["StartDtscreenBlank", "StartDtscreenQix"])
        XCTAssertEqual(SaverChoice.list(variable: nil, actions: titles.keys.sorted()) { titles[$0] }, all)
        XCTAssertEqual(SaverChoice.rows(of: ["StartDtscreenQix"], in: all), [1])
        XCTAssertEqual(SaverChoice.rows(of: ["Other"], in: all), [0])
        XCTAssertEqual(SaverChoice.rows(of: [], in: []), [])
    }

    func testWindows() {
        XCTAssertEqual(WindowBehavior { _ in nil }, WindowBehavior())
        let old = WindowBehavior { $0 == "keyboardFocusPolicy" ? "pointer" : $0 == "secondariesOnTop" ? "True" : nil }
        XCTAssertTrue(old.followsPointer)
        XCTAssertFalse(old.primariesOnTop)
        XCTAssertEqual(WindowBehavior().resources(changedFrom: old), "Dtwm.keyboardFocusPolicy: explicit\nDtwm*secondariesOnTop: False\n")
        XCTAssertEqual(old.resources(changedFrom: old), "")
    }

    func testOptions() throws {
        XCTAssertEqual(try StyleOptions(["-open", "font,Color", "-session", "x"]).open, [.font, .color])
        XCTAssertThrowsError(try StyleOptions(["-open", "fonts"]))
        XCTAssertThrowsError(try StyleOptions(["-open"]))
        XCTAssertEqual(StyleOptions.command("dtstyle", open: [.font, .beep]), ["dtstyle", "-open", "font,beep"])
        XCTAssertEqual(StyleComponent.allCases.map(\.title).prefix(2), ["Color", "Font"])
    }
}
