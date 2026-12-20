import DtSvcCore
import XCTest
@testable import DtSessionSwift

final class MessagesTests: XCTestCase {
    /// ProcessSaveSessionMessage: vtypes and values as dtstyle/dtaction send them.
    func testSaveSessionArguments() throws {
        let request = try XCTUnwrap(SaveRequest(arguments: [
            ("save_type", "Both"), ("shutdown", "True"), ("interact_style", "Errors"),
            ("fast", "True"), ("global", "False"), ("num_sessions_backedup", "4"),
        ]))
        XCTAssertEqual(request.saveType, 2)
        XCTAssertTrue(request.shutdown)
        XCTAssertEqual(request.interactStyle, 1)
        XCTAssertTrue(request.fast)
        XCTAssertFalse(request.global)
        XCTAssertEqual(request.numSessionsBackedup, 4)

        let defaults = try XCTUnwrap(SaveRequest(arguments: [("save_type", "Local"), ("num_sessions_backedup", "0")]))
        XCTAssertEqual(defaults.saveType, 1)
        XCTAssertFalse(defaults.shutdown)
        XCTAssertEqual(defaults.interactStyle, 2)
        XCTAssertNil(defaults.numSessionsBackedup)

        XCTAssertNil(SaveRequest(arguments: [("shutdown", "True")]))
        XCTAssertNil(SaveRequest(arguments: [("save_type", "Everything")]))
    }

    /// PropDtSmStateInfo: 13 CARDINALs in the C order.
    func testStateInfoLayout() throws {
        var state = SessionStateInfo()
        state.startState = 4
        state.confirmMode = 1
        state.sendSettings = true
        state.lockOnTimeoutStatus = true
        state.cycleTimeout = -1
        state.lockTimeout = 600
        state.saverTimeout = 300
        state.displaySpecific = true
        let values = state.cardinals
        XCTAssertEqual(values.count, 13)
        XCTAssertEqual(values[0], 0xFFF) // SM_STATE_ALL
        XCTAssertEqual(Array(values[1...3]), [4, 1, 0])
        XCTAssertEqual(values[9], 600)
        XCTAssertEqual(try XCTUnwrap(SessionStateInfo(values)), state)
        XCTAssertNil(SessionStateInfo(Array(values.prefix(12))))
    }
}
