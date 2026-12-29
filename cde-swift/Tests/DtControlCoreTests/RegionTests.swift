@testable import DtControlCore
import Foundation
import XCTest

final class RegionTests: XCTestCase {
    func testLocaleNames() {
        XCTAssertEqual(LocaleName.title("bg_BG.UTF-8"), "Bulgarian (Bulgaria)")
        XCTAssertEqual(LocaleName.title("sr_RS.UTF-8@latin"), "Serbian (Serbia, latin)")
        XCTAssertEqual(LocaleName.title("xx_YY.UTF-8"), "xx (YY)")
        XCTAssertEqual(LocaleName.installed("C\nC.utf8\nPOSIX\nen_US.utf8\nbg_BG\nbg_BG.utf8\nbg_BG.UTF-8\nsr_RS.utf8@latin\n"),
                       ["bg_BG.UTF-8", "en_US.UTF-8", "C.UTF-8", "sr_RS.UTF-8@latin"])
    }

    func testZones() throws {
        XCTAssertEqual(ClockSettings.zones(table: "# x\nBG\t+4241+02319\tEurope/Sofia\nAQ\t-6617+11031\tAntarctica/Casey\tCasey\n"),
                       ["Europe/Sofia", "Antarctica/Casey"])
        let root = NSTemporaryDirectory() + "zone-\(UUID().uuidString)", files = FileManager.default
        defer { try? files.removeItem(atPath: root) }
        try files.createDirectory(atPath: root + "/etc", withIntermediateDirectories: true)
        XCTAssertNil(ClockSettings.zone(root: root))
        try "Asia/Tokyo\n".write(toFile: root + "/etc/timezone", atomically: true, encoding: .utf8)
        XCTAssertEqual(ClockSettings.zone(root: root), "Asia/Tokyo")
        try files.createSymbolicLink(atPath: root + "/etc/localtime", withDestinationPath: "/usr/share/zoneinfo/Europe/Sofia")
        XCTAssertEqual(ClockSettings.zone(root: root), "Europe/Sofia")
    }

    func testClockCommands() {
        XCTAssertEqual(ClockSettings.setZone("Europe/Sofia", timedate: true), ["timedatectl", "set-timezone", "Europe/Sofia"])
        XCTAssertEqual(ClockSettings.setTime(date: "2028-02-29", time: "7:05", timedate: true)?.last, "2028-02-29 07:05:00")
        for (date, time) in [("2027-02-29", "7:05"), ("2027-13-01", "7:05"), ("2027-01-01", "24:00"), ("x", "1:1"), ("2027-01-01", "")] {
            XCTAssertNil(ClockSettings.setTime(date: date, time: time, timedate: true), date + " " + time)
        }
        XCTAssertTrue(ClockSettings.isAutomatic("yes\n"))
        XCTAssertFalse(ClockSettings.isAutomatic(""))
    }

    func testCursorThemes() throws {
        let root = NSTemporaryDirectory() + "cursors-\(UUID().uuidString)", files = FileManager.default
        defer { try? files.removeItem(atPath: root) }
        for theme in ["one", "two", "empty"] {
            try files.createDirectory(atPath: root + "/\(theme)/cursors", withIntermediateDirectories: true)
        }
        files.createFile(atPath: root + "/one/cursors/left_ptr", contents: Data())
        files.createFile(atPath: root + "/two/cursors/default", contents: Data())
        try "[Icon Theme]\nName=Another\n".write(toFile: root + "/two/index.theme", atomically: true, encoding: .utf8)
        let themes = CursorTheme.installed(in: [root, root + "/missing"])
        XCTAssertEqual(themes.map(\.id), ["two", "one"])
        XCTAssertEqual(themes[0].title, "Another")
        XCTAssertEqual(themes[0].file(["left_ptr", "default"]), root + "/two/cursors/default")
        XCTAssertEqual(CursorTheme.searchPath(environment: ["HOME": "/h", "XCURSOR_PATH": "~/a:/b"]), ["/h/a", "/b"])
    }
}
