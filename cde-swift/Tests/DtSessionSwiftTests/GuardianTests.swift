import XCTest
@testable import DtSessionSwift

final class GuardianTests: XCTestCase {
    func testParentFromStat() {
        XCTAssertEqual(SessionGuardian.parent(stat: "12 (cat) S 7 12 12 0"), 7)
        XCTAssertEqual(SessionGuardian.parent(stat: "12 (a) S 99 (b) R 7 12"), 7)
        XCTAssertNil(SessionGuardian.parent(stat: ""))
    }

    func testDescendantsOnly() {
        let parents: [pid_t: pid_t] = [1: 0, 10: 1, 11: 10, 12: 11, 13: 10, 20: 1, 21: 20]
        XCTAssertEqual(SessionGuardian.descendants(of: 10, parents: parents).sorted(), [11, 12, 13])
        XCTAssertEqual(SessionGuardian.descendants(of: 21, parents: parents), [])
    }
}

final class SessionChildTests: XCTestCase {
    /// A script that leaves a program in the background has ended.
    func testEndIsSeenThoughSomethingStaysBehind() throws {
        let ended = expectation(description: "ended")
        let child = try XCTUnwrap(SessionChild(name: "x", path: "/bin/sh", arguments: ["-c", "sleep 5 & exit 3"],
                                               environment: ["PATH": "/usr/bin:/bin"]) { _, status in
            XCTAssertEqual(status, 3)
            ended.fulfill()
        })
        wait(for: [ended], timeout: 3)
        XCTAssertFalse(child.isRunning)
    }

    func testDirectoryAndSignal() throws {
        let child = try XCTUnwrap(SessionChild(name: "x", path: "/bin/sh", arguments: ["-c", "test \"$PWD\" = /usr && exec sleep 9"],
                                               environment: ["PATH": "/usr/bin:/bin"], directory: "/usr"))
        child.wait(0.5)
        XCTAssertTrue(child.isRunning)
        child.send(SIGTERM)
        child.wait(3)
        XCTAssertFalse(child.isRunning)
        XCTAssertNil(SessionChild(name: "x", path: "/no/such", arguments: [], environment: [:]))
    }
}
