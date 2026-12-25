import XCTest
@testable import DtwmCore

final class ClientDecorationTests: XCTestCase {
    /// _MOTIF_WM_HINTS as GTK headerbars and browsers set it: decorations
    /// flag on, no decorations.
    private let noDecorations = [2, 0, 0, 0, 0]

    func testDecorationHintsRemoveTheFrameByDefault() {
        let policy = MotifWindowPolicy(property: noDecorations)
        XCTAssertFalse(policy.hasTitle)
        XCTAssertFalse(policy.hasBorder)
    }

    func testIgnoringDecorationHintsKeepsTheFrame() {
        let policy = MotifWindowPolicy(property: noDecorations, usesDecorationHints: false)
        XCTAssertTrue(policy.hasTitle)
        XCTAssertTrue(policy.hasBorder)
        XCTAssertTrue(policy.hasResizeHandles)
    }

    func testFunctionHintsStillApplyWhenDecorationHintsAreIgnored() {
        // Functions flag on, only move and close allowed: no resize, no maximize.
        let policy = MotifWindowPolicy(property: [3, (1 << 2) | (1 << 5), 0], usesDecorationHints: false)
        XCTAssertTrue(policy.canMove)
        XCTAssertTrue(policy.canClose)
        XCTAssertFalse(policy.canResize)
        XCTAssertFalse(policy.canMaximize)
        XCTAssertFalse(policy.hasResizeHandles)
    }

    func testShadowExtentsGrowTheWindowAroundTheVisibleArea() {
        let shadow = ClientShadowExtents(left: 23, right: 23, top: 15, bottom: 31)
        let window = shadow.around(FrameRect(x: 0, y: 0, width: 1280, height: 760))
        XCTAssertEqual(window, FrameRect(x: -23, y: -15, width: 1326, height: 806))
        XCTAssertFalse(shadow.isZero)
        XCTAssertEqual(ClientShadowExtents.zero.around(FrameRect(x: 5, y: 6, width: 7, height: 8)),
                       FrameRect(x: 5, y: 6, width: 7, height: 8))
    }
}
