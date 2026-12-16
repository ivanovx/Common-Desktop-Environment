import XCTest
@testable import DtLoginCore

final class QualifyTests: XCTestCase {
    func testFindsFirstExisting() {
        XCTAssertEqual(qualifyWithFirst("passwd", searchPath: "/nonexistent:/etc:/usr"), "/etc/passwd")
    }

    func testMissingReturnsNil() {
        XCTAssertNil(qualifyWithFirst("no-such-file-xyz", searchPath: "/etc:/usr"))
    }
}
