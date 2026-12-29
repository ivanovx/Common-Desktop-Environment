import DesktopModel
import XCTest

final class SessionLocaleTests: XCTestCase {
    func testText() {
        let locale = SessionLocale(formats: "bg_BG.UTF-8", currency: "de_DE.UTF-8@euro")
        XCTAssertEqual(SessionLocale(text: locale.text), locale)
        XCTAssertEqual(SessionLocale(text: "formats = $(reboot)\ncurrency=\nlanguage = bg\n"), SessionLocale())
    }

    func testChanges() {
        let all = SessionLocale(formats: "de", currency: "us")
        let changes = all.changes(to: ["LC_ALL": "fr"], isInstalled: { _ in true })
        // The language of the login stays.
        XCTAssertEqual(changes["LANG"], "fr")
        XCTAssertEqual(changes["LC_ALL"], .some(nil))
        XCTAssertEqual(changes["LC_TIME"], "de")
        XCTAssertEqual(changes["LC_MONETARY"], "us")
        XCTAssertNil(SessionLocale(currency: "us").changes(to: ["LANG": "fr"], isInstalled: { _ in true })["LANG"])
        XCTAssertTrue(all.changes(to: [:], isInstalled: { _ in false }).isEmpty)
    }
}
