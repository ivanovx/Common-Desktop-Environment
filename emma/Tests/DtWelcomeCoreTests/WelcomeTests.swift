import DtWelcomeCore
import Foundation
import XCTest

final class WelcomeTests: XCTestCase {
    func testEveryTopicHasWords() {
        XCTAssertEqual(WelcomeText.english.topics.count, WelcomeTopic.allCases.count)
    }

    func testShowsAtTheFirstLoginOnly() throws {
        let folder = NSTemporaryDirectory() + "welcome-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let state = WelcomeState(home: folder)
        XCTAssertTrue(state.showsAtLogin)
        try state.save(always: false)
        XCTAssertFalse(state.showsAtLogin)
        try state.save(always: true)
        XCTAssertTrue(state.showsAtLogin)
    }
}
