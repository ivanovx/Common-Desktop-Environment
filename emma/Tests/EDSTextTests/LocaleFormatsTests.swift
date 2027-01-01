@testable import EDSText
import XCTest

final class LocaleFormatsTests: XCTestCase {
    func testPlainLocale() throws {
        let formats = try XCTUnwrap(LocaleFormats(locale: "C"))
        XCTAssertEqual(formats.number(1234567.891), "1234567.89")
        XCTAssertEqual(formats.currencyCode, "")
        XCTAssertNil(LocaleFormats(locale: "xx_XX.UTF-8"))
        XCTAssertFalse(LocaleFormats.isInstalled("xx_XX.UTF-8"))
    }

    func testAmericanLocale() throws {
        guard let formats = LocaleFormats(locale: "en_US.UTF-8") else { throw XCTSkip("en_US is not installed") }
        XCTAssertEqual(formats.currencyCode, "USD")
        XCTAssertEqual(formats.money(1234567.89), "$1,234,567.89")
        XCTAssertEqual(formats.number(-1234.5), "-1,234.50")
    }

    func testGroups() {
        XCTAssertEqual(LocaleFormats.text(12345678, 0, ",", ".", [3]), "12.345.678")
        XCTAssertEqual(LocaleFormats.text(12345678, 0, ".", ",", [3, 2]), "1,23,45,678")
        XCTAssertEqual(LocaleFormats.text(0.056, 2, ",", " ", [3]), "0,06")
    }
}
