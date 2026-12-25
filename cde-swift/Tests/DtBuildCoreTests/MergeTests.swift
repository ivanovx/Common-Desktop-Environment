import XCTest
@testable import DtBuildCore

final class MergeTests: XCTestCase {
    func testMessageSource() {
        let s = MessageSource("""
        $ comment
        $set 1
        1 Hello\\tworld
        2 one \\
        two
        $quote "
        3 "quoted \\" text" trailing
        4
        $set 2
        1 other set
        """)
        XCTAssertEqual(s.message(1), "Hello\tworld")
        XCTAssertEqual(s.message(2), "one two")
        XCTAssertEqual(s.message(3), "quoted \" text")
        XCTAssertNil(s.message(4))
        XCTAssertEqual(s.message(1, set: 2), "other set")
    }

    func testMerge() throws {
        let primary = MessageSource("$set 1\n5 30\n")
        let fallback = MessageSource("$set 1\n5 99\n6 12\n")
        var missing: [Int] = []
        let out = try MessageMerge.merge("a: %|nls-5-#1#|\nb: %|nls-6-|\nc: %|nls-7-x|\n% plain %|x",
                                         primary: primary, fallback: fallback) { missing.append($0) }
        XCTAssertEqual(out, "a: 30\nb: 12\nc: ....Missing message #7\n% plain %|x")
        XCTAssertEqual(missing, [7])
        XCTAssertThrowsError(try MessageMerge.merge("%|nls-5x|", primary: primary))
    }

    func testCRLFSource() throws {
        let source = MessageSource("$set 1\r\n1 one\r\n2 two\r\n")
        XCTAssertEqual(try MessageMerge.merge("%|nls-1-#a#| %|nls-2-#b#|\n", primary: source, fallback: nil) { _ in },
                       "one two\n")
    }
}
