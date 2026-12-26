@testable import CDEText
import Foundation
import XCTest

final class CDETextTests: XCTestCase {
    func testPosixTimeIsAsDateFormatter() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for seconds in [0.0, 1_798_156_800, 951_827_696.7] {
            let date = Date(timeIntervalSince1970: seconds)
            for (template, format) in [("MMM dd HH:mm", "%b %d %H:%M"), ("EEE MMM d HH:mm:ss yyyy", "%a %b %-d %H:%M:%S %Y"),
                                       ("h:mm", "%-I:%M"), ("dd.MM.yyyy", "%d.%m.%Y")] {
                formatter.dateFormat = template
                XCTAssertEqual(TimeText.string(seconds, format), formatter.string(from: date), format)
            }
        }
    }

    func testNamesGoByNumberAndIgnoreCase() {
        let names = ["file 10", "File 9", "alpha", "Beta", "file 09b", "file", "яна", "Борис"]
        XCTAssertEqual(names.sorted(by: NameOrder.precedes),
                       ["alpha", "Beta", "file", "File 9", "file 09b", "file 10", "Борис", "яна"])
        XCTAssertFalse(NameOrder.precedes("a", "a"))
        XCTAssertTrue(NameOrder.precedes("A", "a") != NameOrder.precedes("a", "A"))
    }

    func testIgnoringCase() {
        XCTAssertTrue("Терминал — dtterm".containsIgnoringCase("ТЕРМ"))
        XCTAssertTrue("abc".containsIgnoringCase(""))
        XCTAssertFalse("ab".containsIgnoringCase("abc"))
        XCTAssertTrue("Main".equalsIgnoringCase("mAIN"))
    }
}
