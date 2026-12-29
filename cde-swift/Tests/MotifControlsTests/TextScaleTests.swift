import MotifX11
import XCTest

final class TextScaleTests: XCTestCase {
    func testDotsPerInch() {
        XCTAssertEqual(TextScale.dotsPerInch(current: nil, oldPercent: 100, percent: 110, displayFactor: 1), 106)
        XCTAssertEqual(TextScale.dotsPerInch(current: 120, oldPercent: 125, percent: 100, displayFactor: 1), 96)
        // The scale of the display stays as it is.
        XCTAssertEqual(TextScale.dotsPerInch(current: 150, oldPercent: 100, percent: 125, displayFactor: 1), 167)
        XCTAssertEqual(TextScale.dotsPerInch(current: 170, oldPercent: 100, percent: 90, displayFactor: 2), 168)
        XCTAssertEqual(TextScale.dotsPerInch(in: "Xft.dpiX: 1\nXft.dpi:\t120\n"), 120)
    }
}
