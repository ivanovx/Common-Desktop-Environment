import Foundation
import XCTest
@testable import DtPanelCore

/// The SVG icons come before the old CDE bitmaps.
final class IconLocatorTests: XCTestCase {
    private var root = ""

    override func setUpWithError() throws {
        root = NSTemporaryDirectory() + "icons-\(UUID().uuidString)"
        let fm = FileManager.default
        try fm.createDirectory(atPath: root + "/apps", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: root + "/places", withIntermediateDirectories: true)
        for path in ["/apps/accessories-calculator.svg", "/places/folder.svg", "/places/user-trash-symbolic.svg",
                     "/Dtcalc.m.pm", "/Dtcalc.l.pm", "/Dtlegacy.m.pm", "/Dttrsh.m.pm"] {
            XCTAssertTrue(fm.createFile(atPath: root + path, contents: Data("x".utf8)))
        }
    }

    override func tearDown() { try? FileManager.default.removeItem(atPath: root) }

    func testCDENameFindsTheFreedesktopSVG() {
        let locator = IconLocator(directories: [root])
        XCTAssertEqual(locator.path(for: "Dtcalc", resolution: .medium), root + "/apps/accessories-calculator.svg")
        XCTAssertEqual(locator.path(for: "DtdirB", resolution: .medium), root + "/places/folder.svg")
        XCTAssertEqual(locator.path(for: "folder", resolution: .low), root + "/places/folder.svg")
    }

    func testBitmapsWhenThereIsNoSVG() {
        let locator = IconLocator(directories: [root])
        XCTAssertEqual(locator.path(for: "Dtlegacy", resolution: .medium), root + "/Dtlegacy.m.pm")
        XCTAssertNil(locator.path(for: "Nothing", resolution: .medium))
    }

    func testSymbolicIsTheLastResort() {
        let locator = IconLocator(directories: [root])
        // Dttrsh maps to user-trash: only its symbolic SVG exists, so the bitmap wins.
        XCTAssertEqual(locator.path(for: "Dttrsh", resolution: .medium), root + "/Dttrsh.m.pm")
        XCTAssertEqual(locator.path(for: "user-trash", resolution: .medium), root + "/places/user-trash-symbolic.svg")
    }
}
