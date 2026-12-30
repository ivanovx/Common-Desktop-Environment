import Foundation
import XCTest
@testable import DtSessionSwift

final class ScreenLockTests: XCTestCase {
    /// Collects what the locker starts, and ends it as the test says.
    private final class Programs: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [SessionProgram] = []
        var error: Error?

        func start(_ program: SessionProgram) throws {
            if let error { throw error }
            lock.withLock { list.append(program) }
        }
        var started: [SessionProgram] { lock.withLock { list } }

        func wait(for count: Int) -> Bool {
            let deadline = Date().addingTimeInterval(5)
            while started.count < count, Date() < deadline { usleep(5_000) }
            return started.count == count
        }
    }

    func testLocksOnceUntilThePasswordIsGiven() {
        let programs = Programs(), locker = ScreenLocker(start: programs.start)
        locker.lockScreen()
        locker.lockScreen()
        XCTAssertEqual(programs.started.count, 1)
        programs.started[0].ended(0)
        locker.lockScreen()
        XCTAssertEqual(programs.started.count, 2)
    }

    /// Killing the program must not open the screen.
    func testFailureLocksAgain() {
        let programs = Programs(), locker = ScreenLocker(start: programs.start)
        locker.lockScreen()
        for (index, status) in [Int32(139), 1, SessionChild.unknownStatus].enumerated() {
            programs.started[index].ended(status)
            XCTAssertTrue(programs.wait(for: index + 2), "\(status)")
        }
    }

    func testMessageWhenNothingCanCheckThePassword() {
        let programs = Programs(), locker = ScreenLocker(start: programs.start)
        locker.lockScreen()
        programs.started[0].ended(3)
        XCTAssertEqual(programs.started.last?.name, "message")
        locker.lockScreen()
        XCTAssertEqual(programs.started.last?.name, "screen lock")
    }

    func testTimeouts() {
        var saver = SaverResources()
        XCTAssertNil(saver.serverTimeout)
        XCTAssertNil(saver.lockDelay(idle: 0))
        (saver.saverTimeout, saver.lockTimeout) = (0, 1800)
        XCTAssertEqual(saver.serverTimeout, 1800)
        XCTAssertEqual(saver.lockDelay(idle: 1800), 0)
        saver.saverTimeout = 600
        XCTAssertEqual(saver.serverTimeout, 600)
        XCTAssertEqual(saver.lockDelay(idle: 600), 1200)
        (saver.saverTimeout, saver.lockTimeout) = (0, 0)
        XCTAssertEqual(saver.serverTimeout, 0)
        XCTAssertNil(saver.lockDelay(idle: 9999))
    }

    func testSavers() {
        var saver = SaverResources()
        saver.saverList = "StartDtscreenQix StartDtscreenHop"
        XCTAssertEqual(saver.savers, [])
        saver.saverTimeout = 60
        XCTAssertEqual(saver.savers, ["StartDtscreenQix", "StartDtscreenHop"])
        saver.saverList = SaverResources.blank
        XCTAssertEqual(saver.savers, [])
        for _ in 0..<20 { XCTAssertNotEqual(IdleScreen.other(than: 1, count: 3), 1) }
        XCTAssertEqual(IdleScreen.other(than: 0, count: 1), 0)
    }
}
