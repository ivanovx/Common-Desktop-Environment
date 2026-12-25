import XCTest
@testable import DtLoginCore

final class XserversParserTests: XCTestCase {
    func testSplitWordsAndComments() {
        XCTAssertEqual(XserversParser.splitIntoWords("  a  b#c d"), ["a", "b"])
        XCTAssertEqual(XserversParser.splitIntoWords("# nothing"), [])
    }

    func testLocal() {
        let e = XserversParser.parse(line: ":0 local /usr/bin/X :0")
        XCTAssertEqual(e?.name, ":0")
        XCTAssertEqual(e?.type.location, .local)
        XCTAssertEqual(e?.argv, ["/usr/bin/X", ":0"])
        XCTAssertNil(e?.displayClass)
    }

    func testForeignNoArgs() {
        let e = XserversParser.parse(line: "host:0 foreign")
        XCTAssertEqual(e?.type.location, .foreign)
        XCTAssertEqual(e?.argv, [])
    }

    func testClassAndLocalUidAndDevice() {
        let e = XserversParser.parse(line: ":0 Dtlogin local_uid@tty1 bob /usr/bin/X")
        XCTAssertEqual(e?.displayClass, "Dtlogin")
        XCTAssertEqual(e?.typeName, "local_uid")
        XCTAssertEqual(e?.pseudoUser, "bob")
        XCTAssertEqual(e?.gettyLine, "tty1")
        XCTAssertEqual(e?.argv, ["/usr/bin/X"])
    }

    func testGettyNoneBecomesQuestionMarks() {
        XCTAssertEqual(XserversParser.parse(line: ":0 local@none /usr/bin/X")?.gettyLine, "??")
    }

    func testStarUsesHostname() {
        XCTAssertEqual(XserversParser.parse(line: "* local X", hostname: { "box" })?.name, "box:0")
    }

    func testInvalidLines() {
        XCTAssertNil(XserversParser.parse(line: ""))
        XCTAssertNil(XserversParser.parse(line: ":0"))
        XCTAssertNil(XserversParser.parse(line: "# :0 local X"))
    }

    func testMissingUidUserDoesNotCrash() {
        XCTAssertNil(XserversParser.parse(line: ":0 local_uid")?.pseudoUser)
    }
}
