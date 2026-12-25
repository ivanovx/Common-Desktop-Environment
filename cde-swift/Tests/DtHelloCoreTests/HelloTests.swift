import DtHelloCore
import XCTest

final class HelloTests: XCTestCase {
    func testOptions() throws {
        let options = try XCTUnwrap(HelloOptions(["-fground", "red", "-fnt", "x", "-timeout", "30", "-file", "a", "-file", "b"]))
        XCTAssertEqual(options.foreground, "red")
        XCTAssertEqual(options.font, "x")
        XCTAssertEqual(options.timeout, 30)
        XCTAssertEqual(options.files, ["a", "b"])
        XCTAssertNil(HelloOptions(["-nonsense", "1"]))
        XCTAssertNil(HelloOptions(["-string"]))
    }

    func testBadValuesWarn() throws {
        let timeout = try XCTUnwrap(HelloOptions(["-timeout", "0"]))
        XCTAssertEqual(timeout.timeout, 240)
        XCTAssertEqual(timeout.warnings, ["dthello: timeout must be positive"])
        let files = try XCTUnwrap(HelloOptions((0..<6).flatMap { ["-file", "\($0)"] }))
        XCTAssertEqual(files.files.count, 5)
        XCTAssertEqual(files.warnings.count, 1)
    }

    func testLines() {
        XCTAssertEqual(HelloText.lines(string: "a\\nb\n\n", files: ["  x\n\ty\n"], maximum: 9), ["a", "b", "", "x", "y"])
        XCTAssertEqual(HelloText.lines(string: "a", files: ["b\nc"], maximum: 2), ["a", "b"])
        XCTAssertEqual(HelloText.lines(string: "", files: [String(repeating: "z", count: 300)], maximum: 5).last?.count, 160)
    }

    func testFontSizes() {
        XCTAssertEqual(HelloMetrics.size(ofFont: "-adobe-times-bold-i-normal--34-*-*-*-*-*-*-*"), 34)
        XCTAssertEqual(HelloMetrics.size(ofFont: "-adobe-times-bold-i-normal--0-240-*-*-*-*-*-*").map { $0.rounded() }, 33)
        XCTAssertNil(HelloMetrics.size(ofFont: "fixed"))
        XCTAssertEqual(HelloMetrics(screenWidth: 1920).box, 8)
    }
}
